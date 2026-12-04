param (
    [string]$NewEmail
)

# Check if the current directory is inside a git repository
git rev-parse --is-inside-work-tree *>$null
if ($LASTEXITCODE -ne 0) {
    Write-Output "Not a git repository"
    exit 1
}

$CurEmail = git config user.email
$CurName = git config user.name

# If no email argument is provided, print current git user configuration
if ([string]::IsNullOrWhiteSpace($NewEmail)) {
    Write-Output "user.name $CurName"
    Write-Output "user.email $CurEmail"
    exit 0
}

# Check email format (must contain '@')
if ($NewEmail -notmatch "@") {
    Write-Output "Invalid email: $NewEmail"
    exit 1
}

# Extract the username part before '@'
$NewName = $NewEmail.Split('@')[0]

# Configure user.name and user.email only for the current repository
git config user.name "$NewName"
git config user.email "$NewEmail"

Write-Output "Success to update: user.name=$NewName , user.email=$NewEmail"
