[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("Set", "Clear")]
    [string] $Action
)

$ErrorActionPreference = "Stop"
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$envFile = Join-Path $scriptRoot ".env"
$optionalCopilotEnvironmentNames = @(
    "COPILOT_PROVIDER_AZURE_API_VERSION",
    "COPILOT_PROVIDER_WIRE_API",
    "COPILOT_PROVIDER_TRANSPORT",
    "COPILOT_PROVIDER_HEADERS",
    "COPILOT_PROVIDER_WIRE_MODEL",
    "COPILOT_PROVIDER_MODEL_ID",
    "COPILOT_PROVIDER_MAX_PROMPT_TOKENS",
    "COPILOT_PROVIDER_MAX_OUTPUT_TOKENS"
)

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

function Get-PositiveInteger {
    param(
        [hashtable] $Values,
        [string] $Name,
        [int] $Default
    )
    if (-not $Values.ContainsKey($Name) -or [string]::IsNullOrWhiteSpace($Values[$Name])) {
        return $Default
    }
    $value = 0
    if (-not [int]::TryParse($Values[$Name].ToString().Trim(), [ref]$value) -or $value -le 0) {
        throw "$Name must be a positive integer."
    }
    return $value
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

function Get-VsCodeEndpointUrl {
    param(
        [string] $BaseUrl,
        [string] $ApiType
    )

    $normalized = $BaseUrl.TrimEnd("/")
    if ($normalized -notmatch "(?i)/v1$") {
        $normalized = "$normalized/v1"
    }
    $endpoint = if ($ApiType -eq "responses") { "responses" } else { "chat/completions" }
    $url = "$normalized/$endpoint"
    if ($url -match "(?i)://[^/]*services\.ai\.azure\.com/") {
        return "$url`?_vscodeauth=openai.azure"
    }
    return $url
}

function Update-VsCodeModelFile {
    param(
        [string] $UserDataDirectory,
        [hashtable] $Values,
        [string[]] $ModelNames,
        [string] $ApiType,
        [int] $MaxInputTokens,
        [int] $MaxOutputTokens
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
        apiType = $ApiType
        models = @(
            $ModelNames | ForEach-Object {
                [ordered]@{
                    id = $_
                    name = $_
                    url = Get-VsCodeEndpointUrl (Get-RequiredValue $Values "BYOK_BASE_URL") $ApiType
                    toolCalling = $true
                    modelOptions = [ordered]@{ temperature = 1 }
                    maxInputTokens = $MaxInputTokens
                    maxOutputTokens = $MaxOutputTokens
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
    $baseUrl = Get-RequiredValue $values "BYOK_BASE_URL"
    if ($baseUrl -match "(?i)/api/projects/") {
        throw "BYOK_BASE_URL points to a Foundry project API. Use the OpenAI-compatible inference endpoint ending in /openai/v1 instead of /api/projects/<project>."
    }
    $modelNames = @(Get-ModelNames $values)
    $firstModel = $modelNames[0]
    $maxInputTokens = Get-PositiveInteger $values "COPILOT_PROVIDER_MAX_PROMPT_TOKENS" 128000
    $maxOutputTokens = Get-PositiveInteger $values "COPILOT_PROVIDER_MAX_OUTPUT_TOKENS" 16384
    $apiKey = Get-RequiredValue $values "BYOK_API_KEY"

    Set-UserEnvironmentVariable "BYOK_BASE_URL" $baseUrl
    Set-UserEnvironmentVariable "BYOK_MODELS" ($modelNames -join ",")
    Set-UserEnvironmentVariable "BYOK_MODEL" $firstModel
    Set-UserEnvironmentVariable "BYOK_API_KEY" $apiKey
    Set-UserEnvironmentVariable "COPILOT_PROVIDER_BASE_URL" $baseUrl
    Set-UserEnvironmentVariable "COPILOT_PROVIDER_TYPE" "openai"
    Set-UserEnvironmentVariable "COPILOT_PROVIDER_API_KEY" $apiKey
    Set-UserEnvironmentVariable "COPILOT_MODEL" $firstModel
    foreach ($name in $optionalCopilotEnvironmentNames) {
        $value = $null
        if ($values.ContainsKey($name) -and -not [string]::IsNullOrWhiteSpace($values[$name])) {
            $value = [string]$values[$name]
        }
        Set-UserEnvironmentVariable $name $value
    }

    if (-not $values.ContainsKey("BYOK_DISPLAY_NAME") -or [string]::IsNullOrWhiteSpace($values["BYOK_DISPLAY_NAME"])) {
        $values["BYOK_DISPLAY_NAME"] = "Foundry BYOK"
    }
    $apiType = if ($values.ContainsKey("COPILOT_PROVIDER_WIRE_API") -and $values["COPILOT_PROVIDER_WIRE_API"].ToString().Trim().ToLowerInvariant() -eq "responses") { "responses" } else { "chat-completions" }
    Update-VsCodeModelFile "Code\User" $values $modelNames $apiType $maxInputTokens $maxOutputTokens
    Update-VsCodeModelFile "Code - Insiders\User" $values $modelNames $apiType $maxInputTokens $maxOutputTokens
    Write-Host "Configured $($modelNames.Count) model(s). Copilot CLI uses the first model: $firstModel. Restart Copilot CLI, VS Code, and VS Code Insiders."
}
else {
    $environmentNames = @(
        "BYOK_BASE_URL",
        "BYOK_MODELS",
        "BYOK_MODEL",
        "BYOK_API_KEY",
        "COPILOT_PROVIDER_BASE_URL",
        "COPILOT_PROVIDER_TYPE",
        "COPILOT_PROVIDER_API_KEY",
        "COPILOT_MODEL"
    ) + $optionalCopilotEnvironmentNames
    foreach ($name in $environmentNames) {
        Set-UserEnvironmentVariable $name $null
    }
    Write-Host "BYOK user environment variables cleared. Existing VS Code model files were left unchanged."
}
