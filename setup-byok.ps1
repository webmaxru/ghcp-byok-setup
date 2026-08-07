[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("Set", "Clear")]
    [string] $Action
)

$ErrorActionPreference = "Stop"
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$envFile = Join-Path $scriptRoot ".env"

function Read-DotEnv {
    param([string] $Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Missing $Path. Copy .env.example to .env and fill in the Foundry values."
    }

    $values = @{}
    foreach ($line in Get-Content -LiteralPath $Path) {
        $trimmed = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed.StartsWith("#")) {
            continue
        }

        $separator = $trimmed.IndexOf("=")
        if ($separator -lt 1) {
            throw "Invalid .env line: $line"
        }

        $name = $trimmed.Substring(0, $separator).Trim()
        $value = $trimmed.Substring($separator + 1).Trim()
        if (($value.StartsWith('"') -and $value.EndsWith('"')) -or
            ($value.StartsWith("'") -and $value.EndsWith("'"))) {
            $value = $value.Substring(1, $value.Length - 2)
        }
        $values[$name] = $value
    }
    return $values
}

function Set-UserEnvironmentVariable {
    param([string] $Name, [AllowNull()][string] $Value)

    [Environment]::SetEnvironmentVariable($Name, $Value, [EnvironmentVariableTarget]::User)
}

function Get-RequiredValue {
    param([hashtable] $Values, [string] $Name)

    if (-not $Values.ContainsKey($Name) -or [string]::IsNullOrWhiteSpace($Values[$Name])) {
        throw "$Name is required in .env."
    }
    return [string]$Values[$Name]
}

function Get-ModelNames {
    param([hashtable] $Values)

    $modelList = $null
    if ($Values.ContainsKey("BYOK_MODELS") -and -not [string]::IsNullOrWhiteSpace($Values["BYOK_MODELS"])) {
        $modelList = [string]$Values["BYOK_MODELS"]
    }
    elseif ($Values.ContainsKey("BYOK_MODEL") -and -not [string]::IsNullOrWhiteSpace($Values["BYOK_MODEL"])) {
        $modelList = [string]$Values["BYOK_MODEL"]
    }
    else {
        throw "BYOK_MODELS is required in .env. BYOK_MODEL is supported as a single-model fallback."
    }

    $models = @(
        $modelList -split "," |
            ForEach-Object { $_.Trim() } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    )
    if ($models.Count -eq 0) {
        throw "BYOK_MODELS must contain at least one model."
    }
    return $models
}

function Update-VsCodeModelFile {
    param(
        [string] $UserDataDirectory,
        [hashtable] $Values,
        [string[]] $ModelNames
    )

    $userDirectory = Join-Path $env:APPDATA $UserDataDirectory
    $modelFile = Join-Path $userDirectory "chatLanguageModels.json"
    New-Item -ItemType Directory -Path $userDirectory -Force | Out-Null

    $providers = @()
    if (Test-Path -LiteralPath $modelFile -PathType Leaf) {
        Copy-Item -LiteralPath $modelFile -Destination "$modelFile.bak" -Force
        $existing = Get-Content -LiteralPath $modelFile -Raw | ConvertFrom-Json
        if ($null -ne $existing) {
            $providers = @($existing)
        }
    }

    $providerName = Get-RequiredValue $Values "BYOK_DISPLAY_NAME"
    $provider = [ordered]@{
        name = $providerName
        vendor = "customendpoint"
        apiKey = '${input:foundryByokApiKey}'
        apiType = "chat-completions"
        models = @(
            $ModelNames | ForEach-Object {
                [ordered]@{
                    id = $_
                    name = $_
                    url = "$(Get-RequiredValue $Values "BYOK_BASE_URL")/openai/v1/chat/completions"
                    toolCalling = $true
                    maxInputTokens = 128000
                    maxOutputTokens = 16384
                }
            }
        )
    }

    $withoutOurProvider = @($providers | Where-Object { $_.name -ne $providerName })
    $result = @($withoutOurProvider + [pscustomobject]$provider)
    $json = $result | ConvertTo-Json -Depth 20
    Set-Content -LiteralPath $modelFile -Value $json -Encoding utf8
    Write-Host "Configured VS Code model file: $modelFile"
}

if ($Action -eq "Set") {
    $values = Read-DotEnv $envFile
    $baseUrl = (Get-RequiredValue $values "BYOK_BASE_URL").TrimEnd("/")
    $values["BYOK_BASE_URL"] = $baseUrl
    $modelNames = @(Get-ModelNames $values)
    $firstModel = $modelNames[0]
    $apiKey = Get-RequiredValue $values "BYOK_API_KEY"

    Set-UserEnvironmentVariable "BYOK_BASE_URL" $baseUrl
    Set-UserEnvironmentVariable "BYOK_MODELS" ($modelNames -join ",")
    Set-UserEnvironmentVariable "BYOK_MODEL" $firstModel
    Set-UserEnvironmentVariable "BYOK_API_KEY" $apiKey
    Set-UserEnvironmentVariable "COPILOT_PROVIDER_BASE_URL" $baseUrl
    Set-UserEnvironmentVariable "COPILOT_PROVIDER_TYPE" "azure"
    Set-UserEnvironmentVariable "COPILOT_PROVIDER_API_KEY" $apiKey
    Set-UserEnvironmentVariable "COPILOT_MODEL" $firstModel

    if (-not $values.ContainsKey("BYOK_DISPLAY_NAME") -or [string]::IsNullOrWhiteSpace($values["BYOK_DISPLAY_NAME"])) {
        $values["BYOK_DISPLAY_NAME"] = "Foundry BYOK"
    }
    Update-VsCodeModelFile "Code\User" $values $modelNames
    Update-VsCodeModelFile "Code - Insiders\User" $values $modelNames
    Write-Host "Configured $($modelNames.Count) model(s). Copilot CLI uses the first model: $firstModel. Restart Copilot CLI, VS Code, and VS Code Insiders."
}
else {
    foreach ($name in @(
        "BYOK_BASE_URL",
        "BYOK_MODELS",
        "BYOK_MODEL",
        "BYOK_API_KEY",
        "COPILOT_PROVIDER_BASE_URL",
        "COPILOT_PROVIDER_TYPE",
        "COPILOT_PROVIDER_API_KEY",
        "COPILOT_MODEL"
    )) {
        Set-UserEnvironmentVariable $name $null
    }
    Write-Host "BYOK user environment variables cleared. Existing VS Code model files were left unchanged."
}
