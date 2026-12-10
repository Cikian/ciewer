<#--
    品牌信息统一配置（全站唯一入口）

    改这一个文件，所有页面同步生效。
    任何一项留空（""）则对应位置不渲染任何内容，不会留下空壳元素或死链。

    被引入位置：
      - web/commonHeader.ftl   → 所有预览模板（compress / bpmn / media / pdf ...）
      - web/main/*.ftl         → 演示门户页面
-->

<#-- 品牌名称：导航栏品牌、预览页标题等处显示。留空 = 全站不显示品牌 -->
<#assign brandName = "Ciewer">

<#-- 品牌外链：品牌名称点击后跳转的地址（http/https）。留空 = 品牌名称不可点击 -->
<#assign brandUrl = "https://www.cikian.cn">

<#-- 品牌标语：显示在页面页脚。留空 = 不显示 -->
<#assign brandTagline = "">

<#-- 页脚补充文案：显示在品牌标语下方。留空 = 不显示 -->
<#assign brandFooter = "">

<#--
    以下为渲染宏，一般不需要修改。
    用法：<@brandMark/>            → 纯品牌名称（有外链时自动变成 <a>）
          <@brandMark cssClass="x"/>
          <@brandDocTitle suffix="Bpmn"/> → 有品牌时为 "Ciewer Bpmn"，无品牌时仅为 "Bpmn"
-->
<#macro brandMark cssClass="brand-mark" suffix=""><#if brandName?has_content><#if brandUrl?has_content><a class="${cssClass}" href="${brandUrl}" target="_blank" rel="noopener noreferrer">${brandName}<#if suffix?has_content> ${suffix}</#if></a><#else><span class="${cssClass}">${brandName}<#if suffix?has_content> ${suffix}</#if></span></#if><#elseif suffix?has_content><span class="${cssClass}">${suffix}</span></#if></#macro>

<#macro brandDocTitle suffix=""><#if brandName?has_content>${brandName}<#if suffix?has_content> ${suffix}</#if><#elseif suffix?has_content>${suffix}</#if></#macro>
