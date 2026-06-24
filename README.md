# GitSplitter

A PowerShell script to split large files into 50 MB chunks (to bypass Git hosting file size limits) and recombine them later.

## Requirements

- Windows PowerShell 5.1+ (or PowerShell Core 7+ with Windows Forms support for interactive mode)
- No additional modules required

## Usage

```
.\gitsplitter.ps1 [split|combine] <path> [-Force]
```

- **split** – break the file at `<path>` into `filename.part001`, `filename.part002`, etc.
- **combine** – restore the original file from the first part (e.g., `filename.part001`).
- **-Force** – skip confirmation prompts (original/part file deletion).

If you run the script without arguments, an interactive menu will open a file browser for you to pick the file and choose the operation.

## Examples

```powershell
# Split a large file
.\gitsplitter.ps1 split C:\project\bigfile.zip

# Recombine from the first part
.\gitsplitter.ps1 combine C:\project\bigfile.zip.part001

# Split without confirmation prompts
.\gitsplitter.ps1 split C:\project\bigfile.psd -Force
```

## Behavior

- **Split** creates 50 MB chunks and **deletes the original file** after all parts are written.
- **Combine** reassembles the original file and **deletes all part files** afterwards.
- Both actions ask for confirmation unless `-Force` is used.
- The chunk size (50 MB) stays safely below the typical 100 MB Git limit – adjust `$chunkSize` in the script if needed.

## Notes

- Always commit the part files to Git together.  
- When combining, make sure all parts are present in the same folder.
- The combine function expects the first part to be named with the pattern `<original>.<ext>.part001`.
