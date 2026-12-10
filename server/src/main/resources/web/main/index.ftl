<!DOCTYPE html>
<html lang="zh-CN">
<head>
    <meta charset="utf-8"/>
    <meta name="viewport" content="width=device-width, initial-scale=1.0"/>
    <#include "../brand.ftl">
    <title><@brandDocTitle suffix="演示页"/></title>
    <link rel="icon" href="./favicon.ico" type="image/x-icon">
    <link rel="stylesheet" href="css/loading.css"/>
    <link rel="stylesheet" href="bootstrap/css/bootstrap.min.css"/>
    <link rel="stylesheet" href="bootstrap-table/bootstrap-table.min.css"/>
    <link rel="stylesheet" href="css/theme.css"/>
    <link rel="stylesheet" href="css/main-pages.css?v=v2-liquid-glass"/>
    <script type="text/javascript" src="js/jquery-3.6.1.min.js"></script>
    <script type="text/javascript" src="js/jquery.form.min.js"></script>
    <script type="text/javascript" src="bootstrap/js/bootstrap.min.js"></script>
    <script type="text/javascript" src="bootstrap-table/bootstrap-table.min.js"></script>
    <script type="text/javascript" src="js/base64.min.js"></script>
    <script type="text/javascript" src="js/crypto-js.js"></script>
    <script type="text/javascript" src="js/aes.js"></script>
</head>

<body class="app-shell">

<#-- 删除文件验证码弹窗  -->
<#if deleteCaptcha >
<div id="deleteCaptchaModal" class="modal fade" tabindex="-1" role="dialog">
    <div class="modal-dialog modal-sm" role="document">
        <div class="modal-content">
            <div class="modal-header">
                <button type="button" class="close" data-dismiss="modal" aria-label="Close"><span aria-hidden="true">&times;</span></button>
                <h4 class="modal-title">删除文件</h4>
            </div>
            <br>
            <input type="text" id="deleteCaptchaFileName" style="display: none">
            <div class="modal-body input-group">
                <span style="display: table-cell; vertical-align: middle;">
                    <img id="deleteCaptchaImg" alt="deleteCaptchaImg" src="">
                    &nbsp;&nbsp;&nbsp;&nbsp;
                </span>
                <input type="text" id="deleteCaptchaText" class="form-control" placeholder="请输入验证码">
            </div>
            <div class="modal-footer" style="text-align: center">
                <button type="button" id="deleteCaptchaConfirmBtn" class="btn btn-danger">确认删除</button>
                <button type="button" class="btn btn-default" data-dismiss="modal">取消</button>
            </div>
        </div>
    </div>
</div>
</#if>

<header class="site-header">
    <div class="nav-shell glass">
        <#if brandName?has_content><@brandMark cssClass="nav-brand"/></#if>
        <nav class="nav-links" aria-label="主导航">
            <a class="nav-link is-active" href="./index" aria-current="page">首页</a>
            <a class="nav-link" href="./integrated">使用说明</a>
        </nav>
        <a class="nav-cta" href="#demo-lab">开始体验</a>
    </div>
</header>

<div class="page-shell">
    <div class="container" role="main">

        <section class="hero glass-panel">
            <div class="hero-copy">
                <span class="eyebrow">Preview Engine</span>
                <h1 class="hero-title">一套接口，预览所有文件</h1>
                <p class="hero-subtitle">
                    统一承接 5 大文件族群、70+ 常见格式的在线预览。前端只需把文件地址编码后拼到 onlinePreview 入口，即可在浏览器里直接打开文档、图纸、图片与音视频。
                </p>
                <div class="hero-actions">
                    <a class="hero-link primary" href="#demo-lab">开始体验</a>
                    <a class="hero-link secondary" href="./integrated">查看使用说明</a>
                </div>
                <div class="hero-stats">
                    <div class="stat-chip">
                        <strong>70+</strong>
                        <span>支持的文件格式</span>
                    </div>
                    <div class="stat-chip">
                        <strong>5</strong>
                        <span>文件族群覆盖</span>
                    </div>
                    <div class="stat-chip">
                        <strong>1</strong>
                        <span>统一预览入口</span>
                    </div>
                </div>
            </div>
            <div class="hero-visual" aria-hidden="true">
                <div class="doc-stack">
                    <div class="doc-sheet sheet-word">
                        <img src="images/hero-icons/word.svg" alt="">
                        <span>DOCX</span>
                    </div>
                    <div class="doc-sheet sheet-excel">
                        <img src="images/hero-icons/excel.svg" alt="">
                        <span>XLSX</span>
                    </div>
                    <div class="doc-sheet sheet-powerpoint">
                        <img src="images/hero-icons/powerpoint.svg" alt="">
                        <span>PPTX</span>
                    </div>
                    <div class="doc-sheet sheet-pdf">
                        <img src="images/hero-icons/pdf.svg" alt="">
                        <span>PDF</span>
                    </div>
                </div>
            </div>
        </section>

        <div class="section-head">
            <div>
                <span class="eyebrow">Capability Map</span>
                <h2>支持的文件类型</h2>
            </div>
            <p>先快速扫一遍支持范围，再判断它是否适合接入你的业务系统；需要新增格式时，扩展对应的转换链路即可。</p>
        </div>

        <section class="bento">
            <article class="bento-card wide">
                <span class="tag brand">Office</span>
                <h3>办公文档</h3>
                <p>面向日常业务流里最常见的 Office、WPS 与 LibreOffice 文档，输出为可翻页、可搜索的预览。</p>
                <ul>
                    <li>doc / docx / xls / xlsx / ppt / pptx</li>
                    <li>wps / dps / et / ett / wpt</li>
                    <li>odt / ods / odp / ott / fodt / fods</li>
                    <li>csv / tsv</li>
                </ul>
            </article>
            <article class="bento-card wide">
                <span class="tag highlight">Engineering</span>
                <h3>CAD 与 3D</h3>
                <p>覆盖设计、制造与工程协同链路里常见的模型与图纸格式，支持缩放、平移与图层查看。</p>
                <ul>
                    <li>dwg / dxf / dwf / dwt / plt / cf2</li>
                    <li>obj / 3ds / stl / gltf / glb / fbx / dae</li>
                    <li>ifc / step / iges / fcstd / bim / brep</li>
                </ul>
            </article>
            <article class="bento-card">
                <span class="tag">Image</span>
                <h3>图片与图像</h3>
                <p>支持常规位图、多页图像、矢量图，以及较新的移动端图片格式。</p>
                <ul>
                    <li>jpg / png / gif / bmp / webp / heic</li>
                    <li>tif / tiff / tga / svg / wmf / emf</li>
                    <li>缩放 / 翻转 / 镜像</li>
                </ul>
            </article>
            <article class="bento-card">
                <span class="tag brand">Archive</span>
                <h3>压缩与文本</h3>
                <p>压缩包目录浏览、纯文本渲染与源码高亮都属于默认能力范围。</p>
                <ul>
                    <li>zip / rar / jar / tar / gzip / 7z</li>
                    <li>txt / md / xml / java / js / css / py / php</li>
                    <li>目录访问 / 搜索 / 分页</li>
                </ul>
            </article>
            <article class="bento-card">
                <span class="tag warn">Media</span>
                <h3>音视频与邮件</h3>
                <p>覆盖业务里常见的媒体文件与邮件归档场景，兼顾转码和直接预览。</p>
                <ul>
                    <li>mp3 / wav / mp4 / flv / avi / mov / mkv</li>
                    <li>eml / msg 邮件文件</li>
                    <li>epub / ofd / xmind / bpmn / drawio / dcm</li>
                </ul>
            </article>
            <article class="bento-card full">
                <div class="bento-full-head">
                    <span class="tag">Security</span>
                    <h3>接入能力</h3>
                    <p>预览之外，接入时常用的控制项也一并提供，无需二次开发即可对接业务系统。</p>
                </div>
                <ul>
                    <li>AES 加密地址</li>
                    <li>Basic Auth 资源</li>
                    <li>FTP 资源</li>
                    <li>页码定位</li>
                    <li>关键字高亮</li>
                    <li>动态水印</li>
                    <li>访问秘钥</li>
                    <li>缓存刷新</li>
                    <li>跨域代理</li>
                    <li>本地上传 / 目录浏览 / 删除</li>
                </ul>
            </article>
        </section>

        <div class="section-head" id="demo-lab">
            <div>
                <span class="eyebrow">Demo Lab</span>
                <h2>在线试用</h2>
            </div>
            <p>两种入口：直接贴文件 URL，或从本地目录选择文件。所有参数都在提交前拼装，方便对照业务场景逐项验证。</p>
        </div>

        <section class="demo-grid">
            <div class="demo-card">
                <h3>文件链接预览</h3>
                <p>贴入文件地址，按需叠加页码、高亮、水印、AES 与跨域参数，直接在新窗口验证最终效果。</p>
                <#if "${kkkey}" != "false" >
                    <p>
                        程序已启用秘钥访问。
                        <#if isshowkey>
                            当前接入秘钥为 <span class="text-highlight">${kkkey}</span>。
                        <#else>
                            如需秘钥，请联系管理员。
                        </#if>
                    </p>
                </#if>
                <div class="preview-panel">
                    <form action="${baseUrl}onlinePreview" target="_blank" id="previewByUrl">
                        <input type="hidden" name="url"/>
                        <div class="preview-switches">
                            <label><input type="checkbox" name="forceUpdatedCache" value="true"/> 更新缓存</label>
                            <label><input type="checkbox" name="kkagent" value="true"/> 跨域代理</label>
                            <label><input type="checkbox" id="encryption" name="encryption" value="aes"/> AES 加密</label>
                        </div>
                        <div class="preview-grid">
                            <input type="text" id="filePassword" name="filePassword" class="form-control" placeholder="文件密码"/>
                            <input type="text" id="page" name="page" class="form-control" placeholder="页码"/>
                            <input type="text" id="highlightall" name="highlightall" class="form-control" placeholder="高亮关键字"/>
                            <input type="text" id="watermarkTxt" name="watermarkTxt" class="form-control" placeholder="水印文本"/>
                            <#if isshowkey>
                                <input type="text" id="kkkey" name="key" class="form-control" placeholder="接入秘钥"/>
                            </#if>
                        </div>
                        <div class="preview-url">
                            <input type="text" id="_url" class="form-control" placeholder="请输入预览文件 URL，例如 https://example.com/demo.pdf"/>
                            <input type="submit" value="立即预览" class="preview-submit">
                        </div>
                    </form>
                    <div class="alert alert-danger alert-dismissable hide" role="alert" id="previewCheckAlert">
                        <button type="button" class="close" data-dismiss="alert" aria-label="Close">
                            <span aria-hidden="true">&times;</span>
                        </button>
                        <strong>请输入正确的 URL</strong>
                    </div>
                </div>
            </div>

            <aside class="demo-tips">
                <h4>常用参数</h4>
                <dl>
                    <dt>filePassword</dt>
                    <dd>加密文档的打开密码</dd>
                    <dt>page</dt>
                    <dd>指定初始页码</dd>
                    <dt>highlightall</dt>
                    <dd>命中关键字高亮</dd>
                    <dt>watermarkTxt</dt>
                    <dd>叠加动态水印文字</dd>
                    <dt>forceUpdatedCache=true</dt>
                    <dd>忽略缓存重新转换</dd>
                    <dt>kkagent=true</dt>
                    <dd>由服务端代理跨域下载</dd>
                </dl>
            </aside>
        </section>

        <div class="section-head">
            <div>
                <span class="eyebrow">Local Source</span>
                <h2>本地文件</h2>
            </div>
            <p>上传文件或浏览服务端目录，直接预览、搜索与删除。</p>
        </div>

        <section class="files-panel">
            <div class="files-toolbar">
                <#if fileUploadDisable == false>
                    <form enctype="multipart/form-data" id="fileUpload" class="toolbar-group">
                        <input type="file" id="file" name="file" class="form-control"/>
                        <input type="button" id="fileUploadBtn" class="toolbar-btn is-primary" value="上传文件"/>
                        <input type="button" id="newFolderBtn" class="toolbar-btn" value="新建文件夹"/>
                    </form>
                <#else>
                    <div class="toolbar-group">
                        <div class="alert alert-warning">
                            文件上传功能已禁用。如需开启，请修改配置文件或联系管理员。
                        </div>
                    </div>
                </#if>
                <div class="toolbar-group">
                    <input type="text" id="searchInput" class="form-control" placeholder="搜索文件名..." value="${searchText!''}">
                    <button class="toolbar-btn" type="button" onclick="performSearch()">搜索</button>
                    <button class="toolbar-btn" type="button" onclick="clearSearch()">清除</button>
                </div>
            </div>

            <ol class="modern-breadcrumb" id="pathBreadcrumb" style="display: none;">
                <li><a href="javascript:void(0);" onclick="changeDirectory('')">根目录</a></li>
            </ol>

            <table id="table" data-pagination="true"></table>
        </section>
    </div>
</div>

<div class="modal fade" id="newFolderModal" tabindex="-1" role="dialog">
    <div class="modal-dialog" role="document">
        <div class="modal-content">
            <div class="modal-header">
                <button type="button" class="close" data-dismiss="modal" aria-label="Close">
                    <span aria-hidden="true">&times;</span>
                </button>
                <h4 class="modal-title">新建文件夹</h4>
            </div>
            <div class="modal-body">
                <input type="text" id="newFolderName" class="form-control" placeholder="请输入文件夹名称"/>
            </div>
            <div class="modal-footer">
                <button type="button" class="btn toolbar-btn" onclick="createNewFolder()">创建</button>
                <button type="button" class="btn btn-default" data-dismiss="modal">取消</button>
            </div>
        </div>
    </div>
</div>

<div class="loading_container" style="position: fixed;">
    <div class="spinner">
        <div class="spinner-container container1">
            <div class="circle1"></div>
            <div class="circle2"></div>
            <div class="circle3"></div>
            <div class="circle4"></div>
        </div>
        <div class="spinner-container container2">
            <div class="circle1"></div>
            <div class="circle2"></div>
            <div class="circle3"></div>
            <div class="circle4"></div>
        </div>
        <div class="spinner-container container3">
            <div class="circle1"></div>
            <div class="circle2"></div>
            <div class="circle3"></div>
            <div class="circle4"></div>
        </div>
    </div>
</div>
<#if (beian?? && beian != "default") || brandFooter?has_content || brandTagline?has_content>
    <div class="site-footer">
        <#if brandTagline?has_content><span class="footer-tagline">${brandTagline}</span></#if>
        <#if brandFooter?has_content><span>${brandFooter}</span></#if>
        <#if beian?? && beian != "default">
            <a target="_blank" rel="noopener noreferrer" href="https://beian.miit.gov.cn/">${beian}</a>
        </#if>
    </div>
</#if>
<script>
    // 全局变量
    var currentPath = '';
    var currentSearchText = '';
    
    <#if deleteCaptcha >
        $("#deleteCaptchaImg").click(function() {
            $("#deleteCaptchaImg").attr("src","${baseUrl}deleteFile/captcha?timestamp=" + new Date().getTime());
        });
        $("#deleteCaptchaConfirmBtn").click(function() {
            var fileName = $("#deleteCaptchaFileName").val();
            var deleteCaptchaText = $("#deleteCaptchaText").val();
            $.post('${baseUrl}deleteFile', {fileName: fileName, password: deleteCaptchaText}, function(data){
                if (!data.success) {
                    alert(data.msg);
                } else {
                    $('#table').bootstrapTable("refresh", {});
                    $("#deleteCaptchaText").val("");
                    $("#deleteCaptchaModal").modal("hide");
                }
            });
        });
        function deleteFile(fileName, isFolder) {
            var message = isFolder ? '你确定要删除这个文件夹吗？（包含所有子文件）' : '你确定要删除这个文件吗？';
            if (window.confirm(message)) {
                $("#deleteCaptchaImg").click();
                $("#deleteCaptchaFileName").val(fileName);
                $("#deleteCaptchaText").val("");
                $("#deleteCaptchaModal").modal("show");
            }
        }
    <#else>
        function deleteFile(fileName, isFolder) {
            var message = isFolder ? '你确定要删除这个文件夹吗？（包含所有子文件）' : '你确定要删除这个文件吗？';
            if (window.confirm(message)) {
                var password = prompt("请输入文件删除密码");
                if (password === null) {
                    return false;
                }
                $.ajax({
                    url: '${baseUrl}deleteFile',
                    type: 'POST',
                    data: {fileName: fileName, password: password},
                    success: function (data) {
                        if (!data.success) {
                            alert(data.msg);
                        } else {
                            $("#table").bootstrapTable("refresh", {});
                        }
                    }
                });
            } else {
                return false;
            }
        }
    </#if>

    function showLoadingDiv() {
        var height = window.document.documentElement.clientHeight - 1;
        $(".loading_container").css("height", height).show();
    }

    function checkUrl(url) {
        <#if "${kkkey}" != "false" >
            var kkkey = document.getElementById("kkkey");
            if (!kkkey || kkkey.value == "") {
                alert("程序需要秘钥接入，请输入秘钥:<#if isshowkey><#if "${kkkey}" != "false" >${kkkey}</#if><#else>,联系系统管理员获取</#if>");
                return false;
            }
        </#if>
        //url= 协议://(ftp的登录信息)[IP|域名](:端口号)(/或?请求参数)
        var strRegex = '^((https|http|ftp|file)://)'//(https或http或ftp或file)
        var re = new RegExp(strRegex, 'i');//i不区分大小写
        //将url做uri转码后再匹配，解除请求参数中的中文和空字符影响
        return re.test(encodeURI(url));
    }

    $(function () {
        // 初始化面包屑导航
        updateBreadcrumb('');
        
        // 初始化表格
        initTable();
        
        // 新建文件夹按钮事件
        $('#newFolderBtn').click(function() {
            $('#newFolderName').val('');
            $('#newFolderModal').modal('show');
        });
        
        // 上传文件按钮事件
        $("#fileUploadBtn").click(function () {
            uploadFile();
        });
        
        // 预览表单提交处理
        $('#previewByUrl').submit(function(e) {
            e.preventDefault(); // 阻止默认提交行为
            handlePreview();
            return false;
        });
        
        // 搜索框回车键事件
        $('#searchInput').keypress(function(e) {
            if (e.which == 13) {
                performSearch();
                return false;
            }
        });
    });
    

    function initTable() {
        $('#table').bootstrapTable({
            url: 'listFiles',
            method: 'POST',
            contentType: "application/x-www-form-urlencoded",
            queryParams: function(params) {
                return {
                    path: currentPath,
                    searchText: currentSearchText,
                    page: params.offset / params.limit,
                    size: params.limit,
                    sort: params.sort,
                    order: params.order
                };
            },
            responseHandler: function(res) {
                return {
                    rows: res.data,
                    total: res.total
                };
            },
            sidePagination: 'server',
            pagination: true,
            pageSize: ${homePageSize},
            pageNumber: ${homePageNumber}, // 初始化加载页
            pageList: [5, 10, 20, 30, 50, 100],
            search: false,
            searchOnEnterKey: false,
            showSearchButton: false,
            showRefresh: false,
            showColumns: false,
            clickToSelect: true,
            locale: 'zh-CN',
            columns: [{
                field: 'name',
                title: '名称',
                sortable: true,
                width: '40%',
                formatter: function(value, row, index) {
                    var iconClass = row.isDirectory ? 'glyphicon glyphicon-folder-open' : 'glyphicon glyphicon-file';
                    var iconColor = row.isDirectory ? '#f0ad4e' : '#337ab7';
                    
                    // 高亮显示搜索关键词
                    var displayName = value;
                    if (currentSearchText && currentSearchText.trim() !== '') {
                        var regex = new RegExp(currentSearchText, 'gi');
                        displayName = value.replace(regex, function(match) {
                            return '<span class="text-highlight">' + match + '</span>';
                        });
                    }
                    
                    if (row.isDirectory) {
                        return '<span class="' + iconClass + ' file-icon" style="color:' + iconColor + '"></span>' +
                               '<a href="javascript:void(0)" onclick="changeDirectory(\'' + row.fullPath + '\')" class="file-link">' + displayName + '</a>';
                    } else {
                        // 构建预览URL
                        var previewUrl = buildFilePreviewUrl(row);
                        return '<span class="' + iconClass + ' file-icon" style="color:' + iconColor + '"></span>' +
                               '<a target="_blank" href="' + previewUrl + '" class="file-link">' + displayName + '</a>';
                    }
                }
            }, {
                field: 'isDirectory',
                title: '类型',
                sortable: true,
                width: '10%',
                align: 'center',
                formatter: function(value) {
                    return value ? '<span class="label label-warning">文件夹</span>' : '<span class="label label-primary">文件</span>';
                }
            }, {
                field: 'lastModified',
                title: '修改时间',
                sortable: true,
                width: '20%',
                formatter: function(value) {
                    if (value) {
                        return new Date(value).toLocaleString();
                    }
                    return '';
                }
            }, {
                field: 'size',
                title: '大小',
                sortable: true,
                width: '10%',
                align: 'right',
                formatter: function(value, row) {
                    if (row.isDirectory) {
                        return '<span class="text-muted">-</span>';
                    }
                    if (value) {
                        if (value < 1024) {
                            return value + ' B';
                        } else if (value < 1024 * 1024) {
                            return (value / 1024).toFixed(2) + ' KB';
                        } else {
                            return (value / (1024 * 1024)).toFixed(2) + ' MB';
                        }
                    }
                    return '';
                }
            }, {
                field: 'action',
                title: '操作',
                align: 'center',
                width: '20%',
                events: {
                    'click .btn-info': function(e, value, row, index) {
                        if (row.isDirectory) {
                            changeDirectory(row.fullPath);
                        }
                    },
                    'click .btn-success': function(e, value, row, index) {
                        // 预览链接会自动在新窗口打开，这里不需要额外处理
                    },
                    'click .btn-danger': function(e, value, row, index) {
                        if (row.isDirectory) {
                            deleteFile(encodeURIComponent(Base64.encode("http://"+row.fullPath)), true);
                        } else {
                            deleteFile(encodeURIComponent(Base64.encode("http://"+row.relativePath)), false);
                        }
                    }
                },
                formatter: function(value, row, index) {
                    if (row.isDirectory) {
                        return '<button class="btn btn-info btn-sm">进入</button>' +
                               '<button class="btn btn-danger btn-sm" style="margin-left:5px;">删除</button>';
                    } else {
                        var previewUrl = buildFilePreviewUrl(row);
                        return '<a class="btn btn-success btn-sm" target="_blank" href="' + previewUrl + '">预览</a>' +
                               '<button class="btn btn-danger btn-sm" style="margin-left:5px;">删除</button>';
                    }
                }
            }],
            rowStyle: function(row, index) {
                return {
                    classes: row.isDirectory ? 'folder-row' : 'file-row'
                };
            },
            onPostBody: function() {
                // 表格渲染完成后，调整表头对齐方式
                $('.fixed-table-header th').css('vertical-align', 'middle');
            }
        }).on('load-success.bs.table', function (e, data) {
            console.log('表格数据加载成功');
        }).on('load-error.bs.table', function (e, status) {
            console.error('表格数据加载失败:', status);
        });
    }
    
    // 构建文件预览URL
    function buildFilePreviewUrl(row) {
        // 构建预览URL
        var previewUrl = '${baseUrl}onlinePreview?url=' + encodeURIComponent(Base64.encode('${baseUrl}' + row.relativePath));
        <#if "${kkkey}" != "false">
            <#if isshowkey>
                previewUrl += '&key=${kkkey}';
            </#if>
        </#if>
        return previewUrl;
    }
    
    // 切换目录
    function changeDirectory(path) {
        currentPath = path;
        currentSearchText = ''; // 切换目录时清空搜索
        $('#searchInput').val('');
        updateBreadcrumb(path);
        $('#table').bootstrapTable('refresh', {
            silent: true
        });
    }
    
    // 更新面包屑导航
    function updateBreadcrumb(path) {
        var breadcrumb = $('#pathBreadcrumb');
        breadcrumb.empty();
        
        if (path) {
            breadcrumb.show();
            breadcrumb.append('<li><a href="javascript:void(0);" onclick="changeDirectory(\'\')">根目录</a></li>');
            var parts = path.split('/').filter(Boolean);
            var currentPath = '';
            
            parts.forEach(function(part, index) {
                currentPath += (currentPath ? '/' : '') + part;
                if (index < parts.length - 1) {
                    breadcrumb.append('<li><a href="javascript:void(0);" onclick="changeDirectory(\'' + currentPath + '\')">' + part + '</a></li>');
                } else {
                    breadcrumb.append('<li class="active">' + part + '</li>');
                }
            });
        } else {
            breadcrumb.hide();
        }
    }
    
    // 执行搜索
    function performSearch() {
        currentSearchText = $('#searchInput').val().trim();
        $('#table').bootstrapTable('refresh', {
            silent: true
        });
    }
    
    // 清除搜索
    function clearSearch() {
        currentSearchText = '';
        $('#searchInput').val('');
        $('#table').bootstrapTable('refresh', {
            silent: true
        });
    }
    
    // 创建新文件夹
    function createNewFolder() {
        var folderName = $('#newFolderName').val();
        if (!folderName) {
            alert('请输入文件夹名称');
            return;
        }
        
        // 验证文件夹名称合法性
        if (/[<>:"/\\|?*]/.test(folderName)) {
            alert('文件夹名称不能包含以下字符: < > : " / \\ | ? *');
            return;
        }
        
        $.ajax({
            url: 'createFolder',
            type: 'POST',
            data: {
                path: currentPath,
                folderName: folderName
            },
            success: function(response) {
                if (response.code === 0) {
                    $('#newFolderModal').modal('hide');
                    $('#table').bootstrapTable('refresh');
                } else {
                    alert('创建文件夹失败: ' + response.msg);
                }
            },
            error: function() {
                alert('创建文件夹失败，请重试');
            }
        });
    }
    
    // 上传文件
    function uploadFile() {
        var filepath = $("#file").val();
        if(!checkFileSize(filepath)) {
            return false;
        }
        
        // 检查是否选择了文件
        if (!filepath) {
            alert('请选择要上传的文件');
            return false;
        }
        
        showLoadingDiv();
        
        // 创建FormData对象
        var formData = new FormData();
        var file = $('#file')[0].files[0];
        formData.append('file', file);
        formData.append('path', currentPath);
        
        $.ajax({
            url: 'fileUpload',
            type: 'POST',
            data: formData,
            processData: false,
            contentType: false,
            success: function (data) {
                if (data.code === 0) {
                    $('#table').bootstrapTable('refresh');
                    $("#file").val(''); // 清空文件选择
                } else {
                    alert('上传失败: ' + data.msg);
                }
                $(".loading_container").hide();
            },
            error: function () {
                alert('上传失败，请联系管理员');
                $(".loading_container").hide();
            }
        });
    }
    
    // 处理预览
    function handlePreview() {
        var _url = $("#_url").val();
        if (!checkUrl(_url)) {
            $("#previewCheckAlert").addClass("show");
            window.setTimeout(function () {
                $("#previewCheckAlert").removeClass("show");
            }, 3000);
            return false;
        }
        
        var checkbox = document.getElementById('encryption');
        var isChecked = checkbox.checked;
        var urlaes;
        
        if(isChecked){
            password = prompt("<#if isshowaeskey><#if aeskey?? && aeskey != "false" && aeskey != "">接入AES秘钥是：${aeskey}<#else>请向管理员获取AES秘钥</#if><#else>请输入AES秘钥</#if>");
            if (password === null || password === undefined) {
                return false;
            }
            urlaes = aesEncrypt(_url, password);        
        }else{
            urlaes = Base64.encode(_url);
        }
        
        // 构建预览URL
        var previewUrl = buildPreviewUrl(urlaes, isChecked);
        
        // 在新窗口打开
        window.open(previewUrl, '_blank');
    }
    
    // 构建预览URL
    function buildPreviewUrl(encodedUrl, isEncrypted) {
        var baseUrl = '${baseUrl}onlinePreview?';
        var params = [];
        
        // 添加编码后的URL
        params.push('url=' + encodeURIComponent(encodedUrl));
        
        // 添加复选框参数
        if ($('#previewByUrl [name=forceUpdatedCache]').is(':checked')) {
            params.push('forceUpdatedCache=true');
        }
        if ($('#previewByUrl [name=pdfAutoFetch]').is(':checked')) {
            params.push('pdfAutoFetch=true');
        }
        if ($('#previewByUrl [name=kkagent]').is(':checked')) {
            params.push('kkagent=true');
        }
        if (isEncrypted) {
            params.push('encryption=aes');
        }
        
        // 添加文本输入框参数（只添加有值的）
        var filePassword = $('#filePassword').val();
        if (filePassword) {
            params.push('filePassword=' + encodeURIComponent(filePassword));
        }
        
        var page = $('#page').val();
        if (page) {
            params.push('page=' + encodeURIComponent(page));
        }
        
        var highlightall = $('#highlightall').val();
        if (highlightall) {
            params.push('highlightall=' + encodeURIComponent(highlightall));
        }
        
        var watermarkTxt = $('#watermarkTxt').val();
        if (watermarkTxt) {
            params.push('watermarkTxt=' + encodeURIComponent(watermarkTxt));
        }
        
        // 添加接入秘钥参数
        var key = $('#kkkey').val();
        if (key) {
            params.push('key=' + encodeURIComponent(key));
        }
        
        // 返回完整的URL
        return baseUrl + params.join('&');
    }
    
    function checkFileSize(filepath) {
        var daxiao = "${size}";
        daxiao = daxiao.replace("MB", "");
        var maxsize = daxiao * 1024 * 1024;
        var errMsg = "上传的文件不能超过${size}喔！！！";
        var tipMsg = "您的浏览器暂不支持上传，确保上传文件不要超过${size}，建议使用IE、FireFox、Chrome浏览器";
        var warning = "<#if brandName?has_content>${brandName?js_string}：</#if>温馨提示，上传的文件请注意，如果涉及公司或个人涉密文件，请不要上传。如造成损失，概不负责！";
        
        try {
            var filesize = 0;
            var ua = window.navigator.userAgent;
            if (ua.indexOf("MSIE") >= 1) {
                // IE
                var img = new Image();
                img.src = filepath;
                filesize = img.fileSize;
            } else {
                var result = confirm(warning);
                if (!result) {
                    return false;
                }
                filesize = $("#file")[0].files[0].size; //byte
            }
            if (filesize > 0 && filesize > maxsize) {
                alert(errMsg);
                return false;
            } else if (filesize === 0) {
                alert("不能上传0KB文件");
                return false;
            } else if (filesize === -1) {
                alert(tipMsg);
                return false;
            }
        } catch (e) {
            alert("上传失败，请重试");
            return false;
        }
        return true;
    }
    
    function aesEncrypt(encryptString, key) {
        var key = CryptoJS.enc.Utf8.parse(key);
        var srcs = CryptoJS.enc.Utf8.parse(encryptString);
        var encrypted = CryptoJS.AES.encrypt(srcs, key, { mode: CryptoJS.mode.ECB, padding: CryptoJS.pad.Pkcs7 });
        return encrypted.toString();
    }
</script>
</body>
</html>
