# 사진대지 만들기 / Copyright (C) 2026 HS LABS / SPDX-License-Identifier: GPL-3.0-only
# 계약서 사진이나 PDF를 윈도우 내장 OCR로 읽어 클립보드에 넣는다.
# 윈도우 10/11에 들어 있는 Windows PowerShell 5.1에서 실행한다. 인터넷으로 보내는 것은 없다.
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Path, [switch]$NoRun)
$ErrorActionPreference = 'Stop'
$MaxPages = 5   # PDF는 앞쪽만 읽는다. 공사명과 계약 당사자는 보통 앞에 있다.

# 낱말 위치로 줄을 다시 짠다. 표에서는 항목 이름과 값이 다른 줄로 나뉘어 나오기 때문이다.
function Join-Words($Words) {
  $rows = New-Object System.Collections.ArrayList
  foreach ($w in @($Words | Sort-Object { $_.Y + $_.H / 2 })) {
    $mid = $w.Y + $w.H / 2; $hit = $null
    foreach ($r in $rows) {
      if ([Math]::Abs($r.Mid - $mid) -lt 0.5 * [Math]::Min($r.H, $w.H)) { $hit = $r; break }
    }
    if ($null -eq $hit) {
      $hit = New-Object PSObject -Property @{ Mid = $mid; H = $w.H; Items = (New-Object System.Collections.ArrayList) }
      [void]$rows.Add($hit)
    }
    [void]$hit.Items.Add($w)
    $n = $hit.Items.Count
    $hit.Mid = ($hit.Mid * ($n - 1) + $mid) / $n
    $hit.H = ($hit.H * ($n - 1) + $w.H) / $n
  }
  $out = @()
  foreach ($r in @($rows | Sort-Object Mid)) {
    $s = ''; $end = $null
    foreach ($w in @($r.Items | Sort-Object X)) {
      if ($null -ne $end) { if (($w.X - $end) -gt 1.5 * $r.H) { $s += "`t" } else { $s += ' ' } }
      $s += $w.Text; $end = $w.X + $w.W
    }
    $out += $s
  }
  return ($out -join "`r`n")
}

# 주민등록번호 모양은 뒤 7자리를 지운다.
function Hide-Ids([string]$Text) {
  return [regex]::Replace($Text, '(?<!\d)(\d{6})\s*[-~]\s*\d{7}(?!\d)', '$1-*******')
}

if ($NoRun) { return }

Add-Type -AssemblyName System.Windows.Forms
function Show-Message([string]$Text, [string]$Icon) {
  [void][System.Windows.Forms.MessageBox]::Show($Text, '계약서 읽기', 'OK', $Icon)
}

try {
  if ([Environment]::OSVersion.Version.Major -lt 10) {
    Show-Message "이 기능은 윈도우 10이나 11에서만 됩니다.`n계약서 글자를 직접 복사해 붙여넣으면 이 컴퓨터에서도 자동 채우기를 쓸 수 있습니다." 'Warning'
    exit 1
  }
  Add-Type -AssemblyName System.Runtime.WindowsRuntime
  [void][Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime]
  [void][Windows.Globalization.Language, Windows.Foundation, ContentType = WindowsRuntime]
  [void][Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
  [void][Windows.Storage.Streams.RandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
  [void][Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType = WindowsRuntime]
  [void][Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime]
  [void][Windows.Graphics.Imaging.SoftwareBitmap, Windows.Graphics, ContentType = WindowsRuntime]
  [void][Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType = WindowsRuntime]

  $methods = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 }
  $asOperation = @($methods | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
  $asAction = @($methods | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' })[0]
  function Wait-Result($Operation, [Type]$Type) {
    $task = $asOperation.MakeGenericMethod($Type).Invoke($null, @($Operation))
    return $task.GetAwaiter().GetResult()
  }
  function Wait-Action($Action) {
    $task = $asAction.Invoke($null, @($Action))
    [void]$task.GetAwaiter().GetResult()
  }

  $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage((New-Object Windows.Globalization.Language 'ko'))
  if ($null -eq $engine) {
    Show-Message "윈도우에 한국어 글자 읽기 기능이 없습니다.`n`n설정 > 시간 및 언어 > 언어(및 지역)에서 한국어를 추가하고, 한국어의 언어 옵션에서 '광학 문자 인식'을 설치한 뒤 다시 실행해 주세요." 'Warning'
    exit 1
  }

  $files = @($Path | Where-Object { $_ })
  if ($files.Count -eq 0) {
    $dlg = New-Object System.Windows.Forms.OpenFileDialog
    $dlg.Title = '계약서 사진이나 PDF를 고르세요 (여러 장 가능)'
    $dlg.Filter = '계약서 (사진, PDF)|*.pdf;*.jpg;*.jpeg;*.png;*.bmp;*.tif;*.tiff'
    $dlg.Multiselect = $true
    if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { exit 0 }
    $files = @($dlg.FileNames | Sort-Object)
  }

  function Read-Stream($Stream) {
    $decoder = Wait-Result ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($Stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
    $long = [Math]::Max($decoder.PixelWidth, $decoder.PixelHeight)
    $limit = [Math]::Min(4000, [Windows.Media.Ocr.OcrEngine]::MaxImageDimension)
    $scale = 1.0
    if ($long -gt $limit) { $scale = $limit / $long } elseif ($long -lt 1600) { $scale = [Math]::Min(2.0, $limit / $long) }
    $tf = New-Object Windows.Graphics.Imaging.BitmapTransform
    $tf.ScaledWidth = [uint32][Math]::Floor($decoder.PixelWidth * $scale)
    $tf.ScaledHeight = [uint32][Math]::Floor($decoder.PixelHeight * $scale)
    $tf.InterpolationMode = [Windows.Graphics.Imaging.BitmapInterpolationMode]::Fant
    $bmp = Wait-Result ($decoder.GetSoftwareBitmapAsync(
        [Windows.Graphics.Imaging.BitmapPixelFormat]::Bgra8, [Windows.Graphics.Imaging.BitmapAlphaMode]::Premultiplied, $tf,
        [Windows.Graphics.Imaging.ExifOrientationMode]::RespectExifOrientation,
        [Windows.Graphics.Imaging.ColorManagementMode]::DoNotColorManage)) ([Windows.Graphics.Imaging.SoftwareBitmap])
    try {
      $result = Wait-Result ($engine.RecognizeAsync($bmp)) ([Windows.Media.Ocr.OcrResult])
      $angle = 0.0; if ($null -ne $result.TextAngle) { $angle = -1 * [double]$result.TextAngle * [Math]::PI / 180 }
      $cx = $bmp.PixelWidth / 2; $cy = $bmp.PixelHeight / 2; $cos = [Math]::Cos($angle); $sin = [Math]::Sin($angle)
      $words = @(foreach ($line in $result.Lines) { foreach ($w in $line.Words) {
            $b = $w.BoundingRect; $dx = $b.X + $b.Width / 2 - $cx; $dy = $b.Y + $b.Height / 2 - $cy
            New-Object PSObject -Property @{ Text = $w.Text; W = $b.Width; H = $b.Height
              X = $cx + $dx * $cos - $dy * $sin - $b.Width / 2; Y = $cy + $dx * $sin + $dy * $cos - $b.Height / 2 }
          } })
      return (Join-Words $words)
    } finally { $bmp.Dispose() }
  }

  $texts = @(); $note = ''
  foreach ($f in $files) {
    $file = Wait-Result ([Windows.Storage.StorageFile]::GetFileFromPathAsync((Resolve-Path -LiteralPath $f).ProviderPath)) ([Windows.Storage.StorageFile])
    if ([IO.Path]::GetExtension($f) -ieq '.pdf') {
      $pdf = Wait-Result ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync($file)) ([Windows.Data.Pdf.PdfDocument])
      $count = [Math]::Min($MaxPages, $pdf.PageCount)
      if ($pdf.PageCount -gt $MaxPages) { $note = "`nPDF는 앞 $MaxPages 쪽만 읽었습니다." }
      for ($i = 0; $i -lt $count; $i++) {
        $page = $pdf.GetPage([uint32]$i); $mem = New-Object Windows.Storage.Streams.InMemoryRandomAccessStream
        try {
          $opt = New-Object Windows.Data.Pdf.PdfPageRenderOptions
          $ratio = [Math]::Min(3000 / [Math]::Max($page.Size.Width, $page.Size.Height), 4)
          $opt.DestinationWidth = [uint32][Math]::Floor($page.Size.Width * $ratio)
          $opt.DestinationHeight = [uint32][Math]::Floor($page.Size.Height * $ratio)
          Wait-Action ($page.RenderToStreamAsync($mem, $opt))
          $mem.Seek(0)
          $texts += (Read-Stream $mem)
        } finally { $mem.Dispose(); $page.Dispose() }
      }
    } else {
      $stream = Wait-Result ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
      try { $texts += (Read-Stream $stream) } finally { $stream.Dispose() }
    }
  }
  $text = Hide-Ids (($texts -join "`r`n").Trim())
  if (-not $text) { Show-Message '읽은 글자가 없습니다. 더 밝고 반듯하게 찍은 사진으로 다시 해 보세요.' 'Warning'; exit 1 }

  # 계약서 내용이 윈도우 클립보드 기록이나 클라우드 동기화에 남지 않게 표시해 둔다.
  $data = New-Object System.Windows.Forms.DataObject
  $data.SetData([System.Windows.Forms.DataFormats]::UnicodeText, $text)
  foreach ($name in 'CanIncludeInClipboardHistory', 'CanUploadToCloudClipboard') {
    $zero = New-Object System.IO.MemoryStream(, [BitConverter]::GetBytes([int]0))
    $data.SetData($name, $zero)
  }
  [System.Windows.Forms.Clipboard]::SetDataObject($data, $true, 10, 100)
  Show-Message "계약서를 읽었습니다.$note`n`n사진대지 화면에서 '계약서에서 불러오기'를 열고 붙여넣기(Ctrl+V) 하세요." 'Information'
} catch {
  Show-Message "계약서를 읽지 못했습니다.`n`n$($_.Exception.Message)" 'Error'
  exit 1
}
