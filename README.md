# GitHub Copilot BYOK setup for Microsoft Foundry

This project configures Microsoft Foundry models for:

- GitHub Copilot CLI through the documented `COPILOT_*` environment variables.
- VS Code and VS Code Insiders through their `chatLanguageModels.json` custom endpoint configuration.

The API key source is `.env`, which is ignored by Git. On Windows, setup also persists the key in the current user's environment for Copilot CLI; on macOS/Linux, shell profiles source `.env` instead of copying the key. VS Code stores its key through the documented input-variable flow rather than writing the key into its model configuration.

## Setup (all platforms)

1. Copy `.env.example` to `.env` and set `BYOK_BASE_URL`, `BYOK_MODELS`, and `BYOK_API_KEY`. Use the Foundry resource host (for example, `https://<resource>.openai.azure.com`) without `/openai/v1` or another API path. Separate multiple model/deployment IDs with commas. Quote `.env` values that contain spaces or shell-special characters.
2. Run the platform-agnostic Python script:

   ```powershell
   python setup-byok.py set
   ```

Use `python3 setup-byok.py set` on macOS/Linux, or `py setup-byok.py set` on Windows if `python` is not the launcher command.

The script sets user-level environment variables and updates both VS Code model files. On Windows it stores environment variables in the current user's environment. On macOS/Linux it adds a managed block to existing shell profiles (or creates `.profile` on Linux / `.zshrc` on macOS) that sources `.env`, so the API key is not copied into those files. VS Code exposes every model in `BYOK_MODELS`; GitHub Copilot CLI supports one active `COPILOT_MODEL`, so it uses only the first model in the list. If an existing model file is present, it is backed up as `chatLanguageModels.json.bak`. Restart terminals and VS Code after running the script. When VS Code first uses the configured model, enter the API key when prompted.

For backward compatibility, a single `BYOK_MODEL` value can be used instead of `BYOK_MODELS`.

### Copilot CLI routing behavior

For Copilot CLI, `BYOK_BASE_URL` activates BYOK mode. This is a full routing switch, not an additional provider in the built-in model selector: while the provider variables are set, Copilot CLI sends requests to the configured provider and does not use GitHub-hosted built-in models. `COPILOT_MODEL`, `--model`, and the other model variables select models within that active BYOK provider.

Run `clear` and start a new shell before using GitHub-hosted models again:

```powershell
python setup-byok.py clear
```

VS Code and the GitHub Copilot app are different: their model pickers can show GitHub-hosted and custom providers together.

Use `python3 setup-byok.py clear` or `py setup-byok.py clear` as appropriate for your platform. `clear` intentionally leaves VS Code model files unchanged; remove the `Foundry BYOK` provider from the VS Code Language Models editor if it is no longer needed.

The original `setup-byok.ps1 -Action Set|Clear` remains available for Windows users.

The Foundry endpoint must expose the versionless OpenAI v1 API. The setup writes the full `/openai/v1/chat/completions` path for VS Code and lets Copilot CLI's `azure` provider construct its API path. The model must support streaming and tool calling for Copilot CLI and agent use.

## GitHub Copilot app

The GitHub Copilot app supports BYOK providers through **Settings → Model providers**. Follow the [official app documentation](https://docs.github.com/en/copilot/how-tos/github-copilot-app/use-byok-models) to add the provider, base URL, wire API, API key, and any custom headers.

The app configuration is separate from this script:

- The app does not consume the `COPILOT_*` environment variables or VS Code's `chatLanguageModels.json`.
- Provider credentials are stored in the operating system credential store.
- GitHub does not document a file format, command, or public API for importing app providers.

The public [`github/app`](https://github.com/github/app) repository contains release and documentation material, not the app implementation. Although the installed app has private internal provider storage for multiple providers and models, editing that storage or automating the UI would be version-dependent and unsafe for API-key handling. This project therefore leaves Copilot app configuration as a manual step.

## Copilot CLI custom-model warning

If Copilot CLI prints a message such as:

```text
Model "dep-gpt-5.6-sol" is not in the built-in catalog.
Using defaults for: prompt tokens (COPILOT_PROVIDER_MAX_PROMPT_TOKENS),
output tokens (COPILOT_PROVIDER_MAX_OUTPUT_TOKENS).
```

the deployment name is not recognized by Copilot CLI's built-in model catalog. Copilot CLI can still use the model; it simply cannot infer the model's token limits and uses safe defaults. This is not, by itself, a provider or authentication failure.

Set the actual Foundry limits before starting Copilot CLI. The prompt and output limits together must fit within the model's context window:

```powershell
$env:COPILOT_PROVIDER_MAX_PROMPT_TOKENS = "112000"
$env:COPILOT_PROVIDER_MAX_OUTPUT_TOKENS = "16000"
copilot
```

On macOS/Linux:

```bash
export COPILOT_PROVIDER_MAX_PROMPT_TOKENS=112000
export COPILOT_PROVIDER_MAX_OUTPUT_TOKENS=16000
copilot
```

If the deployment name differs from a recognized compatible base model, these optional variables can separate the catalog identity from the model name sent to Foundry:

```powershell
$env:COPILOT_PROVIDER_MODEL_ID = "<recognized-compatible-base-model>"
$env:COPILOT_PROVIDER_WIRE_MODEL = "dep-gpt-5.6-sol"
```

Only set `COPILOT_PROVIDER_MODEL_ID` when the base model is genuinely compatible. For a GPT-5-series deployment whose endpoint supports the Responses API, also set:

```powershell
$env:COPILOT_PROVIDER_WIRE_API = "responses"
```

Otherwise, keep the default Chat Completions API. Run `copilot help providers` for the complete provider configuration reference. The setup scripts currently configure the required BYOK variables only; optional token-limit and model-identity variables must be set separately as shown above.
