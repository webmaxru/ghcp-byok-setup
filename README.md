# GitHub Copilot BYOK setup for Windows

This project configures Azure AI Foundry models for:

- GitHub Copilot CLI through the documented `COPILOT_*` environment variables.
- VS Code and VS Code Insiders through their `chatLanguageModels.json` custom endpoint configuration.

The API key stays in `.env`, which is ignored by Git. VS Code stores its key through the documented input-variable flow rather than writing the key into its model configuration.

## Setup (all platforms)

1. Copy `.env.example` to `.env` and set `BYOK_BASE_URL`, `BYOK_MODELS`, and `BYOK_API_KEY`. Separate multiple model/deployment IDs with commas. Quote `.env` values that contain spaces or shell-special characters.
2. Run the platform-agnostic Python script:

   ```powershell
   python setup-byok.py set
   ```

Use `python3 setup-byok.py set` on macOS/Linux, or `py setup-byok.py set` on Windows if `python` is not the launcher command.

The script sets user-level environment variables and updates both VS Code model files. On Windows it stores environment variables in the current user's environment. On macOS/Linux it adds a managed block to existing shell profiles (or creates `.profile` on Linux / `.zshrc` on macOS) that sources `.env`, so the API key is not copied into those files. VS Code exposes every model in `BYOK_MODELS`; GitHub Copilot CLI supports one active `COPILOT_MODEL`, so it uses only the first model in the list. If an existing model file is present, it is backed up as `chatLanguageModels.json.bak`. Restart applications after running the script. When VS Code first uses the configured model, enter the API key when prompted.

For backward compatibility, a single `BYOK_MODEL` value can be used instead of `BYOK_MODELS`.

To remove the user-level environment variables:

```powershell
python setup-byok.py clear
```

Use `python3 setup-byok.py clear` or `py setup-byok.py clear` as appropriate for your platform. `clear` intentionally leaves VS Code model files unchanged; remove the `Foundry BYOK` provider from the VS Code Language Models editor if it is no longer needed.

The original `setup-byok.ps1 -Action Set|Clear` remains available for Windows users.

The Foundry endpoint must expose an OpenAI-compatible Chat Completions API and the model must support streaming and tool calling for Copilot CLI and agent use.
