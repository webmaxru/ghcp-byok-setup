#!/usr/bin/env python3
"""Configure Azure AI Foundry BYOK models for Copilot CLI and VS Code."""

from __future__ import annotations

import argparse
import json
import os
import re
import shlex
import shutil
import sys
from pathlib import Path
from typing import Dict, List, Optional
from urllib.parse import urlsplit


OPTIONAL_COPILOT_ENVIRONMENT_NAMES = (
    "COPILOT_PROVIDER_AZURE_API_VERSION",
    "COPILOT_PROVIDER_WIRE_API",
    "COPILOT_PROVIDER_TRANSPORT",
    "COPILOT_PROVIDER_HEADERS",
    "COPILOT_PROVIDER_WIRE_MODEL",
    "COPILOT_PROVIDER_MODEL_ID",
    "COPILOT_PROVIDER_MAX_PROMPT_TOKENS",
    "COPILOT_PROVIDER_MAX_OUTPUT_TOKENS",
)
ENVIRONMENT_NAMES = (
    "BYOK_BASE_URL",
    "BYOK_MODELS",
    "BYOK_MODEL",
    "BYOK_API_KEY",
    "COPILOT_PROVIDER_BASE_URL",
    "COPILOT_PROVIDER_TYPE",
    "COPILOT_PROVIDER_API_KEY",
    "COPILOT_MODEL",
    *OPTIONAL_COPILOT_ENVIRONMENT_NAMES,
)
PROFILE_START = "# >>> ghcp-byok-setup >>>"
PROFILE_END = "# <<< ghcp-byok-setup <<<"


def read_dotenv(path: Path) -> Dict[str, str]:
    if not path.is_file():
        raise RuntimeError(
            f"Missing {path}. Copy .env.example to .env and fill in the Foundry values."
        )

    values: Dict[str, str] = {}
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#"):
            continue
        if "=" not in line:
            raise RuntimeError(f"Invalid .env line: {raw_line}")

        name, value = line.split("=", 1)
        name = name.strip()
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in ("'", '"'):
            value = value[1:-1]
        values[name] = value
    return values


def required(values: Dict[str, str], name: str) -> str:
    value = values.get(name, "").strip()
    if not value:
        raise RuntimeError(f"{name} is required in .env.")
    return value


def token_limit(values: Dict[str, str], name: str, default: int) -> int:
    raw = values.get(name, "").strip()
    if not raw:
        return default
    try:
        value = int(raw)
    except ValueError as error:
        raise RuntimeError(f"{name} must be a positive integer.") from error
    if value <= 0:
        raise RuntimeError(f"{name} must be a positive integer.")
    return value


def model_names(values: Dict[str, str]) -> List[str]:
    raw = values.get("BYOK_MODELS", "").strip() or values.get("BYOK_MODEL", "").strip()
    if not raw:
        raise RuntimeError(
            "BYOK_MODELS is required in .env. "
            "BYOK_MODEL is supported as a single-model fallback."
        )

    models = [model.strip() for model in raw.split(",") if model.strip()]
    if not models:
        raise RuntimeError("BYOK_MODELS must contain at least one model.")
    return models


def validate_base_url(base_url: str) -> None:
    parsed = urlsplit(base_url)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        raise RuntimeError(
            "BYOK_BASE_URL must be an absolute http(s) URL."
        )
    if "/api/projects/" in parsed.path.lower():
        raise RuntimeError(
            "BYOK_BASE_URL points to a Foundry project API. "
            "Use the OpenAI-compatible inference endpoint ending in /openai/v1 "
            "instead of /api/projects/<project>."
        )


def vscode_endpoint_url(base_url: str, api_type: str) -> str:
    normalized = base_url.rstrip("/")
    path = urlsplit(normalized).path.rstrip("/").lower()
    versioned = normalized if path.endswith("/v1") else f"{normalized}/v1"
    endpoint = "responses" if api_type == "responses" else "chat/completions"
    url = f"{versioned}/{endpoint}"
    hostname = (urlsplit(url).hostname or "").lower()
    if hostname.endswith("services.ai.azure.com"):
        return f"{url}?_vscodeauth=openai.azure"
    return url


def vscode_model_file(application: str) -> Path:
    home = Path.home()
    if sys.platform == "win32":
        root = Path(os.environ.get("APPDATA", home / "AppData" / "Roaming"))
    elif sys.platform == "darwin":
        root = home / "Library" / "Application Support"
    else:
        root = Path(os.environ.get("XDG_CONFIG_HOME", home / ".config"))
    return root / application / "User" / "chatLanguageModels.json"


def update_vscode_model_file(
    path: Path,
    base_url: str,
    display_name: str,
    models: List[str],
    api_type: str,
    max_input_tokens: int,
    max_output_tokens: int,
) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    providers = []
    if path.is_file():
        shutil.copy2(path, Path(f"{path}.bak"))
        existing = json.loads(path.read_text(encoding="utf-8"))
        if not isinstance(existing, list):
            raise RuntimeError(f"{path} must contain a JSON array of providers.")
        if not all(isinstance(item, dict) for item in existing):
            raise RuntimeError(f"{path} contains a provider that is not a JSON object.")
        providers = existing

    provider = {
        "name": display_name,
        "vendor": "customendpoint",
        "apiKey": "${input:foundryByokApiKey}",
        "apiType": api_type,
        "models": [
            {
                "id": model,
                "name": model,
                "url": vscode_endpoint_url(base_url, api_type),
                "toolCalling": True,
                "modelOptions": {"temperature": 1},
                "maxInputTokens": max_input_tokens,
                "maxOutputTokens": max_output_tokens,
            }
            for model in models
        ],
    }
    providers = [item for item in providers if item.get("name") != display_name]
    providers.append(provider)
    path.write_text(json.dumps(providers, indent=2) + "\n", encoding="utf-8")
    print(f"Configured VS Code model file: {path}")


def set_windows_environment(values: Dict[str, Optional[str]]) -> None:
    import winreg

    with winreg.OpenKey(
        winreg.HKEY_CURRENT_USER, "Environment", 0, winreg.KEY_SET_VALUE
    ) as key:
        for name, value in values.items():
            if value is None:
                try:
                    winreg.DeleteValue(key, name)
                except FileNotFoundError:
                    pass
                continue
            winreg.SetValueEx(key, name, 0, winreg.REG_SZ, value)


def clear_windows_environment() -> None:
    import winreg

    with winreg.OpenKey(
        winreg.HKEY_CURRENT_USER, "Environment", 0, winreg.KEY_SET_VALUE
    ) as key:
        for name in ENVIRONMENT_NAMES:
            try:
                winreg.DeleteValue(key, name)
            except FileNotFoundError:
                pass


def profile_paths() -> List[Path]:
    home = Path.home()
    candidates = [
        home / ".bashrc",
        home / ".zshrc",
        home / ".profile",
        home / ".bash_profile",
        home / ".zprofile",
    ]
    existing = [path for path in candidates if path.exists()]
    if existing:
        return existing
    return [home / (".zshrc" if sys.platform == "darwin" else ".profile")]


def profile_block(env_path: Path) -> str:
    quoted_path = shlex.quote(str(env_path))
    return f"""{PROFILE_START}
if [ -f {quoted_path} ]; then
    set -a
    . {quoted_path}
    set +a
    if [ -n "${{BYOK_MODELS:-}}" ]; then
        export BYOK_MODEL="${{BYOK_MODELS%%,*}}"
    fi
    export COPILOT_PROVIDER_BASE_URL="$BYOK_BASE_URL"
    export COPILOT_PROVIDER_TYPE="openai"
    export COPILOT_PROVIDER_API_KEY="$BYOK_API_KEY"
    export COPILOT_MODEL="$BYOK_MODEL"
fi
{PROFILE_END}"""


def update_profile(path: Path, block: Optional[str]) -> None:
    text = path.read_text(encoding="utf-8") if path.exists() else ""
    pattern = re.compile(
        rf"{re.escape(PROFILE_START)}.*?{re.escape(PROFILE_END)}\n?",
        re.DOTALL,
    )
    if block is None:
        updated = pattern.sub("", text)
    elif pattern.search(text):
        updated = pattern.sub(lambda _match: block + "\n", text)
    else:
        separator = "" if not text or text.endswith("\n") else "\n"
        updated = text + separator + block + "\n"

    if updated != text:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(updated, encoding="utf-8")


def set_posix_environment(env_path: Path) -> None:
    block = profile_block(env_path)
    for path in profile_paths():
        update_profile(path, block)
        print(f"Configured shell environment: {path}")


def clear_posix_environment() -> None:
    for path in profile_paths():
        if path.exists():
            update_profile(path, None)
            print(f"Cleared shell environment: {path}")


def configure(env_path: Path) -> None:
    values = read_dotenv(env_path)
    base_url = required(values, "BYOK_BASE_URL")
    validate_base_url(base_url)
    models = model_names(values)
    api_key = required(values, "BYOK_API_KEY")
    display_name = values.get("BYOK_DISPLAY_NAME", "").strip() or "Foundry BYOK"
    first_model = models[0]
    max_input_tokens = token_limit(values, "COPILOT_PROVIDER_MAX_PROMPT_TOKENS", 128000)
    max_output_tokens = token_limit(values, "COPILOT_PROVIDER_MAX_OUTPUT_TOKENS", 16384)
    vscode_api_type = (
        "responses"
        if values.get("COPILOT_PROVIDER_WIRE_API", "").strip().lower() == "responses"
        else "chat-completions"
    )

    environment = {
        "BYOK_BASE_URL": base_url,
        "BYOK_MODELS": ",".join(models),
        "BYOK_MODEL": first_model,
        "BYOK_API_KEY": api_key,
        "COPILOT_PROVIDER_BASE_URL": base_url,
        "COPILOT_PROVIDER_TYPE": "openai",
        "COPILOT_PROVIDER_API_KEY": api_key,
        "COPILOT_MODEL": first_model,
    }
    for name in OPTIONAL_COPILOT_ENVIRONMENT_NAMES:
        environment[name] = values.get(name, "").strip() or None
    if sys.platform == "win32":
        set_windows_environment(environment)
    else:
        set_posix_environment(env_path)

    for application in ("Code", "Code - Insiders"):
        update_vscode_model_file(
            vscode_model_file(application),
            base_url,
            display_name,
            models,
            vscode_api_type,
            max_input_tokens,
            max_output_tokens,
        )
    print(
        f"Configured {len(models)} model(s). "
        f"Copilot CLI uses the first model: {first_model}."
    )
    print("Restart Copilot CLI, VS Code, and VS Code Insiders.")


def clear(env_path: Path) -> None:
    if sys.platform == "win32":
        clear_windows_environment()
    else:
        clear_posix_environment()
    print("Existing VS Code model files were left unchanged.")
    print("Restart terminals and applications for environment changes to take effect.")


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Configure or clear Azure AI Foundry BYOK settings."
    )
    parser.add_argument("action", choices=("set", "clear"))
    args = parser.parse_args()
    env_path = Path(__file__).resolve().parent / ".env"
    try:
        if args.action == "set":
            configure(env_path)
        else:
            clear(env_path)
    except (OSError, RuntimeError, ValueError) as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
