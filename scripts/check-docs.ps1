<#
check-docs.ps1 · 开工包文档一致性巡检（lin-coding-skill）

用途：生成后审计（TASK-17）前置自动预检，降低人工漏检。校验项：
  1. 十份文件齐备（按 front matter 的 doc_id 识别；INT-DOC 缺省为 WARN）
  2. 编码规范遵循声明齐备（十份文件 + TASK-CHECKLIST 共 11 处）
  3. front matter 必填字段（framework / frontend_build / coding_guide）
  4. 黑名单词（酌情 / 原则上 / 尽量 / 适当 / 相关 记 FAIL；"等"字收尾记 WARN）
  5. 编号回链（文件 1 全部 FR 必须出现在文件 5 与文件 9；DEF 编号连续；OI 编号有源头）
  6. 开工指南零占位符（文件 10 全文禁止 TBD / 待补充 / TODO / （略））

用法：powershell -ExecutionPolicy Bypass -File scripts\check-docs.ps1 -PackageDir "D:\dist\lin-crm"
退出码：0 = 无 FAIL；1 = 存在 FAIL（须修正后重跑）
#>
param(
    [Parameter(Mandatory = $true)]
    [string]$PackageDir
)

$failCount = 0
$warnCount = 0

function Report-Fail([string]$msg) {
    $script:failCount++
    Write-Output ("[FAIL] " + $msg)
}

function Report-Warn([string]$msg) {
    $script:warnCount++
    Write-Output ("[WARN] " + $msg)
}

if (-not (Test-Path $PackageDir)) {
    Write-Output ("[FAIL] 输出目录不存在: " + $PackageDir)
    exit 1
}

$mdFiles = @(Get-ChildItem -Path $PackageDir -Filter *.md -File)
if ($mdFiles.Count -eq 0) {
    Write-Output ("[FAIL] 目录内没有 md 文件: " + $PackageDir)
    exit 1
}

# 1. doc_id 识别与文件齐备
$docMap = @{}
foreach ($f in $mdFiles) {
    $head = ((Get-Content -Path $f.FullName -Encoding UTF8 -TotalCount 40) -join "`n")
    $m = [regex]::Match($head, 'doc_id:\s*([A-Za-z0-9_\-]+)')
    if ($m.Success) {
        $docMap[$f.Name] = $m.Groups[1].Value.ToUpper()
    } else {
        $docMap[$f.Name] = ""
    }
}

$requiredKeys = @('REQ-LIST', 'DB-TASK', 'BE-TASK', 'FE-TASK', 'MASTER-REC', 'INT-POINT', 'SELFTEST', 'TEST-DOC', 'KICKOFF-GUIDE')
foreach ($key in $requiredKeys) {
    $hit = @($docMap.GetEnumerator() | Where-Object { $_.Value -like ("*" + $key + "*") })
    if ($hit.Count -eq 0) {
        Report-Fail ("缺少文件（doc_id 应含 " + $key + "）")
    }
}
$intDocHit = @($docMap.GetEnumerator() | Where-Object { $_.Value -like "*INT-DOC*" })
if ($intDocHit.Count -eq 0) {
    Report-Warn "未发现 INT-DOC 文档（仅当文件 6 存在下游提供且本期已实现的点位时必产，否则应在交付汇报说明）"
}

$checklistPath = Join-Path $PackageDir "TASK-CHECKLIST.md"
if (-not (Test-Path $checklistPath)) {
    Report-Fail "缺少 TASK-CHECKLIST.md"
}

# 2. 编码规范声明 + 3. front matter
$declareTargets = @($mdFiles | Where-Object { $_.Name -ne "TASK-CHECKLIST.md" })
$declareOk = 0
foreach ($f in $declareTargets) {
    $text = Get-Content -Path $f.FullName -Raw -Encoding UTF8
    if ($text -match 'coding-guide 00') {
        $declareOk++
    } else {
        Report-Fail ("缺少编码规范遵循声明: " + $f.Name)
    }
    $head = ((($text -split "`n") | Select-Object -First 40) -join "`n")
    if ($head -notmatch '(?m)^framework:') {
        Report-Fail ("front matter 缺 framework: " + $f.Name)
    }
    if ($head -notmatch '(?m)^frontend_build:') {
        Report-Fail ("front matter 缺 frontend_build: " + $f.Name)
    }
    if ($head -notmatch '(?m)^coding_guide:') {
        Report-Fail ("front matter 缺 coding_guide: " + $f.Name)
    }
}
if (Test-Path $checklistPath) {
    $t = Get-Content -Path $checklistPath -Raw -Encoding UTF8
    if ($t -match 'coding-guide 00') {
        $declareOk++
    } else {
        Report-Fail "TASK-CHECKLIST 缺少编码规范遵循声明"
    }
}
$expectDeclare = $declareTargets.Count + 1
if ($declareOk -lt $expectDeclare) {
    Report-Fail ("编码规范声明齐备数 = " + $declareOk + "，应 >= " + $expectDeclare + "（" + $declareTargets.Count + " 份文件各 1 处 + TASK-CHECKLIST 1 处）")
}

# 4. 黑名单词（引用源 PRD 的引用行以 > 开头，按 SOP 允许除外）
$banned = '酌情|原则上|尽量|适当|相关'
foreach ($f in $mdFiles) {
    $lines = @(Get-Content -Path $f.FullName -Encoding UTF8)
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*>') { continue }
        if ($line -match $banned) {
            Report-Fail ($f.Name + ":" + ($i + 1) + " 命中黑名单词: " + $Matches[0])
        }
        if ($line -match '等[，。、；）]') {
            Report-Warn ($f.Name + ":" + ($i + 1) + " 疑似黑名单用法（等字收尾），请人工确认")
        }
    }
}

# 5. 编号回链
$reqFile = @($mdFiles | Where-Object { $docMap[$_.Name] -like "*REQ-LIST*" })[0]
$recFile = @($mdFiles | Where-Object { $docMap[$_.Name] -like "*MASTER-REC*" })[0]
$testFile = @($mdFiles | Where-Object { $docMap[$_.Name] -like "*TEST-DOC*" })[0]

if ($null -eq $reqFile) {
    Report-Fail "找不到文件 1（doc_id 含 REQ-LIST），FR 回链无法核对"
} else {
    $frPattern = 'FR-[A-Za-z0-9_\u4e00-\u9fa5\-]+-\d+'
    $frSet = @([regex]::Matches((Get-Content $reqFile.FullName -Raw -Encoding UTF8), $frPattern) | ForEach-Object { $_.Value } | Sort-Object -Unique)
    if ($frSet.Count -eq 0) {
        Report-Fail "文件 1 未提取到任何 FR 编号，请确认编号格式 FR-{模块}-{序号}"
    } else {
        foreach ($target in @($recFile, $testFile)) {
            if ($null -eq $target) {
                Report-Fail "缺少对账总表或测试文档，FR 回链无法核对"
                continue
            }
            $txt = Get-Content $target.FullName -Raw -Encoding UTF8
            $missing = @($frSet | Where-Object { $txt -notmatch [regex]::Escape($_) })
            if ($missing.Count -gt 0) {
                Report-Fail ($target.Name + " 未覆盖 FR: " + ($missing -join ', '))
            }
        }
    }
}

$defNums = @()
foreach ($f in @($mdFiles | Where-Object { $docMap[$_.Name] -like "*SELFTEST*" -or $docMap[$_.Name] -like "*TEST-DOC*" })) {
    $txt = Get-Content $f.FullName -Raw -Encoding UTF8
    $defNums += @([regex]::Matches($txt, 'DEF-(\d+)') | ForEach-Object { [int]$_.Groups[1].Value })
}
if ($defNums.Count -gt 0) {
    $maxDef = ($defNums | Measure-Object -Maximum).Maximum
    $missingDef = @(1..$maxDef | Where-Object { $defNums -notcontains $_ })
    if ($missingDef.Count -gt 0) {
        Report-Warn ("DEF 编号不连续，缺: " + ($missingDef -join ', '))
    }
}

$oiPattern = 'OI-[A-Z]{1,3}\d+'
if ($null -ne $reqFile) {
    $oiSet = @([regex]::Matches((Get-Content $reqFile.FullName -Raw -Encoding UTF8), $oiPattern) | ForEach-Object { $_.Value } | Sort-Object -Unique)
    $unknownOi = @()
    foreach ($f in $mdFiles) {
        if ($f.FullName -eq $reqFile.FullName) { continue }
        $ids = @([regex]::Matches((Get-Content $f.FullName -Raw -Encoding UTF8), $oiPattern) | ForEach-Object { $_.Value } | Sort-Object -Unique)
        foreach ($id in $ids) {
            if ($oiSet -notcontains $id) { $unknownOi += ($id + "@" + $f.Name) }
        }
    }
    if ($unknownOi.Count -gt 0) {
        Report-Warn ("OI 编号未在文件 1 登记: " + (($unknownOi | Sort-Object -Unique) -join ', '))
    }
}

# 6. 开工指南零占位符（文件 10 必须最后汇总生成，不得留占位符）
$kickFile = @($mdFiles | Where-Object { $docMap[$_.Name] -like "*KICKOFF-GUIDE*" })[0]
if ($null -eq $kickFile) {
    Report-Fail "找不到开工指南（doc_id 应含 KICKOFF-GUIDE）"
} else {
    $txt = Get-Content $kickFile.FullName -Raw -Encoding UTF8
    $phCount = @([regex]::Matches($txt, 'TBD|待补充|TODO|（略）')).Count
    if ($phCount -gt 0) {
        Report-Fail ("开工指南存在占位符 " + $phCount + " 处（禁止 TBD / 待补充 / TODO / （略））: " + $kickFile.Name)
    }
}

Write-Output ""
Write-Output ("巡检结果：FAIL " + $failCount + " 项，WARN " + $warnCount + " 项")
if ($failCount -gt 0) {
    Write-Output "结论：不通过（修正后重跑本脚本）"
    exit 1
}
Write-Output "结论：通过（可进入十维审计 A1~A10）"
exit 0
