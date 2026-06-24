<#
.SYNOPSIS
    Splits large files into 50 MB parts (for Git) or recombines them.
.DESCRIPTION
    Use 'split' to break a file into *.part001, *.part002, … chunks.
    Use 'combine' and point to the first part (*.part001) to restore the original.
    Original file is removed after splitting; part files are removed after combining.
.EXAMPLE
    .\SplitCombine.ps1 split  C:\bigfile.zip
    .\SplitCombine.ps1 combine C:\bigfile.zip.part001
    .\SplitCombine.ps1                     # interactive mode (file dialog)
#>

param(
    [ValidateSet('split', 'combine', '')]
    [string]$Operation,

    [string]$Path,

    [switch]$Force   # Skip deletion confirmation prompts
)

# ---------- Helper: open file dialog ----------
function Get-FileFromDialog {
    param(
        [string]$Title = "Select a file",
        [string]$Filter = "All files (*.*)|*.*"
    )
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    $dialog.Title = $Title
    $dialog.Filter = $Filter
    $dialog.CheckFileExists = $true
    if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        return $dialog.FileName
    }
    else {
        return $null
    }
}

# ---------- Interactive fallback ----------
if (-not $Operation -or -not $Path) {
    Write-Host "Interactive mode (no or incomplete arguments provided)." -ForegroundColor Cyan

    # Ask for operation if missing
    if (-not $Operation) {
        do {
            $Operation = Read-Host "Enter operation (split/combine)"
        } while ($Operation -notin 'split','combine')
    }

    # Ask for path via file dialog if missing
    if (-not $Path) {
        if ($Operation -eq 'split') {
            $title = "Select the file to SPLIT"
            $filter = "All files (*.*)|*.*"
        }
        else {
            $title = "Select the FIRST part file (e.g., *.part001) to COMBINE"
            $filter = "Part files (*.part*)|*.part*|All files (*.*)|*.*"
        }
        $selected = Get-FileFromDialog -Title $title -Filter $filter
        if (-not $selected) {
            Write-Error "No file selected. Exiting."
            exit 1
        }
        $Path = $selected
    }
}

# ---------- Split function ----------
function Split-File {
    param(
        [string]$FilePath,
        [bool]$Force
    )

    $file = Get-Item -Path $FilePath -ErrorAction Stop
    if ($file.PSIsContainer) {
        Write-Error "Path is a directory, not a file."
        return
    }

    # Confirm deletion of the original file
    if (-not $Force) {
        $confirm = Read-Host "Split will DELETE the original file '$($file.Name)' after completion. Proceed? (y/n)"
        if ($confirm -notmatch '^[yY]') {
            Write-Host "Aborted by user."
            return
        }
    }

    $chunkSize = 50MB
    $bufferSize = 1MB
    $partNumber = 1
    $partWidth = 3

    $sourceStream = [System.IO.File]::OpenRead($file.FullName)
    try {
        $totalBytes = $sourceStream.Length
        $bytesRemaining = $totalBytes
        $buffer = New-Object byte[] $bufferSize

        while ($bytesRemaining -gt 0) {
            $partName = "{0}.part{1:D$partWidth}" -f $file.FullName, $partNumber
            Write-Host "Creating $partName ..."
            $destStream = [System.IO.File]::Create($partName)
            try {
                $bytesToWrite = [Math]::Min($chunkSize, $bytesRemaining)
                $written = 0
                while ($written -lt $bytesToWrite) {
                    $read = $sourceStream.Read($buffer, 0, [Math]::Min($bufferSize, $bytesToWrite - $written))
                    if ($read -eq 0) { break }
                    $destStream.Write($buffer, 0, $read)
                    $written += $read
                }
                $bytesRemaining -= $written
            }
            finally {
                $destStream.Dispose()
            }
            $partNumber++
        }

        # 🔁 CRITICAL FIX: Close the source file so it can be deleted
        $sourceStream.Close()
        $sourceStream.Dispose()

        Write-Host "Split complete. Removing original file..."
        Remove-Item -Path $file.FullName -Force
        Write-Host "Original file deleted."
    }
    catch {
        # Ensure stream is closed even on error
        if ($sourceStream) {
            $sourceStream.Close()
            $sourceStream.Dispose()
        }
        throw
    }
}

# ---------- Combine function ----------
function Combine-File {
    param(
        [string]$FirstPartPath,
        [bool]$Force
    )

    $firstPart = Get-Item -Path $FirstPartPath -ErrorAction Stop
    $dir = $firstPart.DirectoryName
    $name = $firstPart.Name

    # Detect base name and part number width
    if ($name -match '^(.*)\.part(\d+)$') {
        $baseName = $Matches[1]
        $firstNumberStr = $Matches[2]
        $width = $firstNumberStr.Length
        $firstNumber = [int]$firstNumberStr
        if ($firstNumber -ne 1) {
            Write-Warning "First part number is not 1 ($firstNumber). Make sure you selected the very first part."
        }
    }
    else {
        Write-Error "The filename '$name' does not match the pattern '<name>.part<NNN>'. Cannot combine."
        return
    }

    # Collect all sequential parts
    $partNumber = 1
    $partFiles = @()
    while ($true) {
        $partName = "{0}.part{1:D$width}" -f $baseName, $partNumber
        $partPath = Join-Path $dir $partName
        if (Test-Path -Path $partPath) {
            $partFiles += $partPath
            $partNumber++
        }
        else {
            break
        }
    }

    if ($partFiles.Count -eq 0) {
        Write-Error "No parts found for '$baseName' in '$dir'."
        return
    }

    $outputFile = Join-Path $dir $baseName

    # Prompt before overwriting the output file
    if (Test-Path $outputFile) {
        $response = Read-Host "Output file '$outputFile' already exists. Overwrite? (y/n)"
        if ($response -notmatch '^[yY]') {
            Write-Host "Aborted."
            return
        }
    }

    # Confirm deletion of part files after successful combine
    if (-not $Force) {
        $confirm = Read-Host "All $($partFiles.Count) part files will be DELETED after combining. Proceed? (y/n)"
        if ($confirm -notmatch '^[yY]') {
            Write-Host "Aborted."
            return
        }
    }

    Write-Host "Combining $($partFiles.Count) parts into '$outputFile' ..."
    $destStream = [System.IO.File]::Create($outputFile)
    try {
        foreach ($part in $partFiles) {
            $bytes = [System.IO.File]::ReadAllBytes($part)
            $destStream.Write($bytes, 0, $bytes.Length)
        }
        Write-Host "Combine complete. File restored: $outputFile"

        # Close the destination stream before deleting parts
        $destStream.Close()
        $destStream.Dispose()

        Write-Host "Removing part files..."
        foreach ($part in $partFiles) {
            Remove-Item -Path $part -Force
        }
        Write-Host "Part files deleted."
    }
    finally {
        if ($destStream) { $destStream.Dispose() }
    }
}

# ---------- Main dispatch ----------
switch ($Operation) {
    'split'   { Split-File   -FilePath $Path -Force:$Force.IsPresent }
    'combine' { Combine-File -FirstPartPath $Path -Force:$Force.IsPresent }
}