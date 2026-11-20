<#
.SYNOPSIS
    一键发版：本地编译 → 上传 → 服务器重建容器 → 自检

.DESCRIPTION
    在这台 Windows 开发机上运行（需要 D:\maven 和 FE 的 node_modules 已就绪）。
    只上传「构建产物 + 部署文件」，不在服务器上编译 —— 因为那台机器出口带宽
    只有 ~0.5MB/s，拉 Maven/Node 镜像和依赖要等很久。

.EXAMPLE
    pwsh deploy\push.ps1              # 全量发版
    pwsh deploy\push.ps1 -SkipBuild   # 只传现有产物（改过配置时用）
#>
param(
    [string]$Server = "root@YOUR_SERVER_IP",
    [string]$RemoteDir = "/www/wwwroot/serviceAnalysis",
    [switch]$SkipBuild
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$Deploy   = Join-Path $RepoRoot "deploy"
$Artifacts = Join-Path $Deploy "artifacts"

function Step($msg) { Write-Host "`n=== $msg ===" -ForegroundColor Cyan }
function Ok($msg)   { Write-Host "  [OK] $msg" -ForegroundColor Green }

# ── 1. 构建后端 jar ────────────────────────────────────────────────
if (-not $SkipBuild) {
    Step "构建后端（mvn package）"
    Push-Location (Join-Path $RepoRoot "BE")
    & "D:\maven\bin\mvn.cmd" -B -q -DskipTests package
    if ($LASTEXITCODE -ne 0) { throw "mvn 构建失败" }
    Pop-Location
    Ok "jar 构建完成"

    Step "构建前端（pnpm build）"
    Push-Location (Join-Path $RepoRoot "FE")
    & npm run build
    if ($LASTEXITCODE -ne 0) { throw "前端构建失败" }
    Pop-Location
    Ok "dist 构建完成"
}

# ── 2. 收集产物 ────────────────────────────────────────────────────
Step "收集产物到 deploy/artifacts"
New-Item -ItemType Directory -Force -Path $Artifacts | Out-Null
$jar = Get-ChildItem (Join-Path $RepoRoot "BE\target\be-*.jar") |
       Where-Object { $_.Name -notlike "*.original" } | Select-Object -First 1
if (-not $jar) { throw "找不到 be-*.jar，先构建" }
Copy-Item $jar.FullName (Join-Path $Artifacts "be.jar") -Force
if (Test-Path (Join-Path $Artifacts "dist")) { Remove-Item (Join-Path $Artifacts "dist") -Recurse -Force }
Copy-Item (Join-Path $RepoRoot "FE\dist") (Join-Path $Artifacts "dist") -Recurse -Force
Ok ("be.jar {0:N1} MB" -f ((Get-Item (Join-Path $Artifacts "be.jar")).Length / 1MB))

# ── 3. 上传产物 + 部署文件 ─────────────────────────────────────────
Step "上传到服务器"
scp -o BatchMode=yes (Join-Path $Artifacts "be.jar") "${Server}:$RemoteDir/deploy/artifacts/be.jar"
if ($LASTEXITCODE -ne 0) { throw "上传 be.jar 失败" }

# dist 用 tar 传，避免几百个小文件逐个建连接
$tmpTgz = Join-Path $env:TEMP "sa-dist.tgz"
Push-Location $Artifacts
tar -czf $tmpTgz dist
Pop-Location
scp -o BatchMode=yes $tmpTgz "${Server}:/tmp/sa-dist.tgz"
ssh -o BatchMode=yes $Server "cd $RemoteDir/deploy/artifacts && rm -rf dist && tar -xzf /tmp/sa-dist.tgz && rm -f /tmp/sa-dist.tgz"
Ok "产物已上传"

# 部署相关文件（compose / Dockerfile / nginx / 脚本）每次都同步一遍
$files = @("docker-compose.yml","Dockerfile.backend","Dockerfile.frontend","Dockerfile.geoserver",
           "nginx.conf","deploy.sh",".env.example","maven-settings.xml")
foreach ($f in $files) {
    scp -o BatchMode=yes (Join-Path $Deploy $f) "${Server}:$RemoteDir/deploy/$f"
}
ssh -o BatchMode=yes $Server "cd $RemoteDir/deploy && sed -i 's/\r`$//' deploy.sh && chmod +x deploy.sh"
Ok "部署文件已同步"

# ── 4. 服务器上重建并重启 ──────────────────────────────────────────
Step "重建镜像并重启"
ssh -o BatchMode=yes $Server "cd $RemoteDir/deploy && docker compose build backend web 2>&1 | tail -5 && docker compose up -d 2>&1 | tail -6"

Step "四层自检"
ssh -o BatchMode=yes $Server "cd $RemoteDir/deploy && ./deploy.sh check"

Write-Host "`n发版完成 → https://project4.dawnivers.top" -ForegroundColor Green
