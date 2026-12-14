<#
  PC 정리 스크립트 (Windows PowerShell 5.1 / PowerShell 7)

  - 기본 실행은 "미리보기"만 합니다. 아무것도 지우지 않습니다.
  - -Apply 를 붙이면 확인 후 실제로 정리하며, 모두 "휴지통"으로 이동합니다(복원 가능).

  지키는 것:
    * 문서\Zoom 폴더 전체
    * 이름에 claude / anthropic 이 들어간 파일·폴더 (그런 것이 들어 있는 폴더도 통째로 보존)
    * Outlook 메일 파일, OneNote, PowerShell 프로필 등 중요 폴더
    * 숨김/시스템 파일 (desktop.ini 등)

  정리 대상 (기본):  문서, 동영상, 다운로드 폴더 안의 항목 + 바탕화면의 설치 파일(.exe/.msi 등)
  선택 옵션:         -IncludeDesktop  -IncludePictures  -IncludeMusic

  사용법 (스크립트가 있는 폴더에서):
    미리보기:  powershell -ExecutionPolicy Bypass -File .\cleanup.ps1
    실제 정리: powershell -ExecutionPolicy Bypass -File .\cleanup.ps1 -Apply
#>
param(
    [switch]$Apply,
    [switch]$IncludeDesktop,
    [switch]$IncludePictures,
    [switch]$IncludeMusic
)

Add-Type -AssemblyName Microsoft.VisualBasic

$docs     = [Environment]::GetFolderPath('MyDocuments')
$videos   = [Environment]::GetFolderPath('MyVideos')
$desktop  = [Environment]::GetFolderPath('Desktop')
$downloads = Join-Path $env:USERPROFILE 'Downloads'

# 통째로 보존할 경로
$keepPaths = @(
    (Join-Path $docs 'Zoom')
)
# 이 이름이 들어간 항목은 보존 (Claude Code 관련)
$keepNamePatterns = @('*claude*', '*anthropic*')
# 지우면 곤란한 문서 하위 폴더 (보존)
$protectedNames = @(
    'Outlook Files', 'Outlook 파일', 'OneNote Notebooks', 'OneNote 전자 필기장',
    'WindowsPowerShell', 'PowerShell', 'Custom Office Templates', '사용자 지정 Office 서식 파일'
)
$installerExt = @('.exe', '.msi', '.msix', '.msixbundle', '.appx', '.appxbundle')

$targets = @($docs, $videos, $downloads)
if ($IncludeDesktop)  { $targets += $desktop }
if ($IncludePictures) { $targets += [Environment]::GetFolderPath('MyPictures') }
if ($IncludeMusic)    { $targets += [Environment]::GetFolderPath('MyMusic') }

function Test-KeepName([string]$name) {
    foreach ($p in $keepNamePatterns) { if ($name -like $p) { return $true } }
    return $false
}

function Test-KeepPath([string]$full) {
    foreach ($k in $keepPaths) {
        if ($full -ieq $k) { return $true }                          # 보존 경로 자체
        if ($k.StartsWith($full + '\', 'OrdinalIgnoreCase')) { return $true }  # 보존 경로를 품은 상위 폴더
        if ($full.StartsWith($k + '\', 'OrdinalIgnoreCase')) { return $true }  # 보존 경로 안쪽
    }
    return $false
}

$toDelete = New-Object System.Collections.Generic.List[object]
$kept     = New-Object System.Collections.Generic.List[object]

function Add-Candidate($item) {
    $reason = $null
    $size = 0
    if (Test-KeepPath $item.FullName)          { $reason = '보존 경로(Zoom)' }
    elseif (Test-KeepName $item.Name)          { $reason = 'Claude 관련' }
    elseif ($protectedNames -contains $item.Name) { $reason = '중요 폴더' }

    if ($item.PSIsContainer) {
        $files = @(Get-ChildItem -LiteralPath $item.FullName -Recurse -Force -ErrorAction SilentlyContinue)
        $size = ($files | Where-Object { -not $_.PSIsContainer } | Measure-Object Length -Sum).Sum
        if (-not $size) { $size = 0 }
        if (-not $reason) {
            $hit = $files | Where-Object { Test-KeepName $_.Name } | Select-Object -First 1
            if ($hit) { $reason = "안에 Claude 관련 항목 있음 ($($hit.Name))" }
        }
    } else {
        $size = $item.Length
    }

    $row = [pscustomobject]@{
        Path   = $item.FullName
        Type   = $(if ($item.PSIsContainer) { '폴더' } else { '파일' })
        SizeMB = [math]::Round($size / 1MB, 1)
        Note   = $reason
    }
    if ($reason) { $kept.Add($row) } else { $toDelete.Add($row) }
}

foreach ($t in ($targets | Select-Object -Unique)) {
    if (-not (Test-Path -LiteralPath $t)) { continue }
    # -Force 를 쓰지 않으므로 숨김/시스템 항목은 건너뜀
    foreach ($item in Get-ChildItem -LiteralPath $t -ErrorAction SilentlyContinue) {
        Add-Candidate $item
    }
}

# 바탕화면을 통째로 정리하지 않는 경우에도 설치 파일은 정리
if (-not $IncludeDesktop -and (Test-Path -LiteralPath $desktop)) {
    Get-ChildItem -LiteralPath $desktop -File -ErrorAction SilentlyContinue |
        Where-Object { $installerExt -contains $_.Extension.ToLower() } |
        ForEach-Object { Add-Candidate $_ }
}

Write-Host ''
Write-Host '=== 보존할 항목 ===' -ForegroundColor Green
if ($kept.Count) { $kept | Format-Table -AutoSize -Wrap | Out-Host } else { Write-Host '(없음)' }

Write-Host '=== 정리(휴지통 이동) 대상 ===' -ForegroundColor Yellow
if (-not $toDelete.Count) { Write-Host '정리할 항목이 없습니다.'; return }
$toDelete | Sort-Object SizeMB -Descending | Format-Table Type, SizeMB, Path -AutoSize -Wrap | Out-Host
$totalMB = ($toDelete | Measure-Object SizeMB -Sum).Sum
Write-Host ("총 {0}개, 약 {1:N1} MB ({2:N2} GB)" -f $toDelete.Count, $totalMB, ($totalMB / 1024)) -ForegroundColor Yellow

$report = Join-Path $PSScriptRoot 'cleanup-preview.csv'
$toDelete | Export-Csv -LiteralPath $report -NoTypeInformation -Encoding UTF8
Write-Host "목록 저장: $report"

if (-not $Apply) {
    Write-Host ''
    Write-Host '미리보기만 했습니다. 실제로 정리하려면 -Apply 를 붙여 다시 실행하세요.' -ForegroundColor Cyan
    return
}

Write-Host ''
$answer = Read-Host '위 항목을 모두 휴지통으로 옮길까요? (y 입력 시 진행)'
if ($answer -ne 'y') { Write-Host '취소했습니다.'; return }

$ok = 0; $fail = 0
foreach ($row in $toDelete) {
    try {
        if ($row.Type -eq '폴더') {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($row.Path, 'OnlyErrorDialogs', 'SendToRecycleBin')
        } else {
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($row.Path, 'OnlyErrorDialogs', 'SendToRecycleBin')
        }
        $ok++
    } catch {
        $fail++
        Write-Host "실패: $($row.Path) - $($_.Exception.Message)" -ForegroundColor Red
    }
}
Write-Host ("완료: {0}개 휴지통으로 이동, {1}개 실패" -f $ok, $fail) -ForegroundColor Green
Write-Host '확인 후 휴지통을 비우면 디스크 공간이 실제로 확보됩니다.'
