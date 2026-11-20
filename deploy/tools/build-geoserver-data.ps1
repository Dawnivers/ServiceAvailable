<#
.SYNOPSIS
    从本地 GeoServer 安装目录生成「部署用」的最小数据目录

.DESCRIPTION
    把 D:\geoserver\data_dir（27 MB，含 18MB 日志 + 一堆 demo 工作区）
    裁成上线只需要的那一小撮（约 0.4 MB），输出到 deploy\geoserver_data\。

    ★ 为什么需要这个脚本：2026-11-04 第一次部署时手工裁剪，把 www/ 当成
      demo 数据排除了，结果地图上 POI 图标全变成**灰色方块**。
      原因是 poi_icons.sld 用 ExternalGraphic 引用了：

          http://localhost:8080/geoserver/www/icons/school.svg

      这个 /geoserver/www/ 就是数据目录下的 www/ 文件夹。
      文件不在 → GeoServer 画不出图 → 退化成灰色占位方块。
      所以 www/icons 是**必需项**，不是 demo。

.PARAMETER SourceDir
    本地 GeoServer 数据目录，默认 D:\geoserver\data_dir

.PARAMETER TargetDir
    输出目录，默认 <仓库>\deploy\geoserver_data

.EXAMPLE
    pwsh deploy\tools\build-geoserver-data.ps1
#>
param(
    [string]$SourceDir = "D:\geoserver\data_dir",
    [string]$TargetDir = (Join-Path (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)) "geoserver_data")
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $SourceDir)) { throw "找不到本地 GeoServer 数据目录：$SourceDir" }

Write-Host "源目录 : $SourceDir"
Write-Host "目标   : $TargetDir`n"

if (Test-Path $TargetDir) { Remove-Item $TargetDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null

# ── 1. 顶层全局配置 ────────────────────────────────────────────────
#  这些决定服务开关、日志、GWC 全局配额。缺文件 GeoServer 也能起来，
#  但会把配置重置成默认值。
$topFiles = @("global.xml","logging.xml","wms.xml","wfs.xml","wcs.xml","wmts.xml","gwc-gs.xml")
foreach ($f in $topFiles) {
    if (Test-Path (Join-Path $SourceDir $f)) {
        Copy-Item (Join-Path $SourceDir $f) $TargetDir
        Write-Host "  + $f"
    }
}

# ── 2. 安全配置（★ 绝不能丢 geoserver.jceks）────────────────────────
#  数据源密码在 datastore.xml 里存成 crypt1:xxx，
#  解密用的密钥就在 security\geoserver.jceks。丢了 → 图层全 500。
foreach ($d in @("security","user_projections","palettes","plugIns","legendsamples","validation","layergroups","gwc","gwc-layers")) {
    if (Test-Path (Join-Path $SourceDir $d)) {
        Copy-Item (Join-Path $SourceDir $d) $TargetDir -Recurse -Force
        Write-Host "  + $d\"
    }
}

# ── 3. 全局样式目录（含 icons 子目录，SLD 也引用它）──────────────────
Copy-Item (Join-Path $SourceDir "styles") $TargetDir -Recurse -Force
Write-Host "  + styles\  （含 icons\*.svg）"

# ── 4. ★ www\icons —— 地图图标的真实位置 ────────────────────────────
#  poi_icons.sld 里 xlink:href="http://localhost:8080/geoserver/www/icons/xxx.svg"
#  少这个目录 = 图标全变灰方块（2026-11-04 踩过）。
New-Item -ItemType Directory -Force -Path (Join-Path $TargetDir "www\icons") | Out-Null
Copy-Item (Join-Path $SourceDir "www\icons\*") (Join-Path $TargetDir "www\icons") -Force
Write-Host "  + www\icons\  （★ 少了它图标变灰方块）"

# ── 5. 只带 wuhan 一个工作区（其余是 cite/sf/tiger 等 demo）─────────
New-Item -ItemType Directory -Force -Path (Join-Path $TargetDir "workspaces") | Out-Null
Copy-Item (Join-Path $SourceDir "workspaces\wuhan") (Join-Path $TargetDir "workspaces") -Recurse -Force
Write-Host "  + workspaces\wuhan\  （3 图层 + 9 个 SLD）"

# ── 6. 自检：关键文件一个都不能少 ───────────────────────────────────
Write-Host "`n自检："
$checks = @(
    @{ Path = "security\geoserver.jceks";                            Desc = "加密密钥库（解数据源密码）" },
    @{ Path = "workspaces\wuhan\spatial_db\datastore.xml";           Desc = "数据源定义" },
    @{ Path = "workspaces\wuhan\styles\poi_icons.sld";               Desc = "POI 图标样式" },
    @{ Path = "workspaces\wuhan\styles\grid_total.sld";              Desc = "热力图样式" },
    @{ Path = "www\icons\school.svg";                                Desc = "★ 学校图标（灰方块元凶）" },
    @{ Path = "www\icons\hospital.svg";                              Desc = "★ 医院图标" },
    @{ Path = "global.xml";                                          Desc = "全局配置" }
)
$bad = 0
foreach ($c in $checks) {
    $ok = Test-Path (Join-Path $TargetDir $c.Path)
    if (-not $ok) { $bad++ }
    Write-Host ("  [{0}] {1,-46} {2}" -f $(if ($ok) { "OK" } else { "!!" }), $c.Path, $c.Desc)
}

$s = (Get-ChildItem $TargetDir -Recurse -File | Measure-Object Length -Sum)
Write-Host ("`n完成：{0} 个文件，{1:N2} MB（原始 {2:N1} MB）" -f `
    $s.Count, ($s.Sum / 1MB), ((Get-ChildItem $SourceDir -Recurse -File | Measure-Object Length -Sum).Sum / 1MB))

if ($bad -gt 0) { throw "有 $bad 个必需文件缺失，别急着部署" }
Write-Host "下一步：把这个目录传到服务器 deploy/geoserver_data/，然后 docker compose restart geoserver"
