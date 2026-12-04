# Check if the current directory is inside a git work tree
git rev-parse --is-inside-work-tree *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Error "Not a git repository"
    exit 1
}

# Fix messy file paths in git status
git config --global core.quotepath false

# Fix messy commit messages in git log
git config --global i18n.commitencoding utf-8
git config --global i18n.logoutputencoding utf-8

Write-Host "Git encoding configuration updated successfully." -ForegroundColor Green
