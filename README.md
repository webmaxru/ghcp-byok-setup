# GitHub Copilot BYOK setup for Windows

This project configures Azure AI Foundry models for:

- GitHub Copilot CLI through the documented `COPILOT_*` environment variables.
- VS Code and VS Code Insiders through their `chatLanguageModels.json` custom endpoint configuration.

The API key stays in `.env`, which is ignored by Git, for Copilot CLI configuration. VS Code does **not** read `BYOK_API_KEY` or any other environment variable for Custom Endpoint providers. It requires a one-time key entry in the VS Code UI and then stores that key in encrypted Secret Storage.

New to Microsoft Foundry? Follow the [end-to-end custom-model guide](GUIDE.md) to create a project, deploy and test a model, collect the correct endpoint and key, and configure each supported Copilot client.

## Setup (all platforms)

1. Copy `.env.example` to `.env` and set `BYOK_BASE_URL`, `BYOK_MODELS`, and `BYOK_API_KEY`. Separate multiple model/deployment IDs with commas. Quote `.env` values that contain spaces or shell-special characters.
2. Run the platform-agnostic Python script:

   ```powershell
   python setup-byok.py set
   ```

Use `python3 setup-byok.py set` on macOS/Linux, or `py setup-byok.py set` on Windows if `python` is not the launcher command.

The script sets user-level environment variables and updates both VS Code model files. On Windows it stores environment variables in the current user's environment. On macOS/Linux it adds a managed block to existing shell profiles (or creates `.profile` on Linux / `.zshrc` on macOS) that sources `.env`, so the API key is not copied into those files. VS Code exposes every model in `BYOK_MODELS`; GitHub Copilot CLI supports one active `COPILOT_MODEL`, so it uses only the first model in the list. If an existing model file is present, it is backed up as `chatLanguageModels.json.bak`. Restart applications after running the script. **The script cannot populate VS Code's secret programmatically:** when the configured provider is first used, enter the value of `BYOK_API_KEY` in the VS Code prompt. This is intentional because VS Code does not resolve `${input:...}` from `.env` or process environment variables.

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

## Publishing changes

After every completed change, commit and push the change to `main`. If this
repository is connected to a hosted article or documentation site, run that
site's deployment step after the push and confirm the published revision. This
repository does not currently contain an automated deployment workflow, so the
hosting-specific deployment command must be run separately.

The Foundry endpoint must expose an OpenAI-compatible inference API and the model must support streaming and tool calling for Copilot CLI and agent use. For Microsoft Foundry, use the resource endpoint ending in `/openai/v1`, for example `https://<resource>.services.ai.azure.com/openai/v1`. Do not use a project API URL such as `/api/projects/<project>`; that is a different Foundry API surface and requires `api-version` query parameters.

For VS Code, the scripts add `?_vscodeauth=openai.azure` to `services.ai.azure.com` model URLs. This is **not an official VS Code or Foundry configuration property**. It is an undocumented compatibility workaround for VS Code Custom Endpoint's hostname-based authentication selection: the `openai.azure` marker makes VS Code send the key as `api-key`, which Foundry expects. The query parameter name is ignored by Foundry and is not added to Copilot CLI's base URL. See [VS Code issue #317810](https://github.com/microsoft/vscode/issues/317810) for the authentication-header behavior. The workaround affects authentication-header selection only; it does not provide a way to inject the key into VS Code Secret Storage.

VS Code custom endpoints use Chat Completions by default. When `COPILOT_PROVIDER_WIRE_API=responses` is set, the setup script also generates VS Code models with `apiType: "responses"` and URLs ending in `/responses`. This requires a Responses-compatible deployment and current VS Code support; otherwise leave the variable unset to generate `/chat/completions` configuration.

GPT-5-family deployments that only support the default sampling setting must receive `temperature: 1`. The generated VS Code model entries therefore include `modelOptions.temperature = 1`, preventing VS Code's default `0.1` request value from being rejected.

The generated VS Code `maxInputTokens` and `maxOutputTokens` values use `COPILOT_PROVIDER_MAX_PROMPT_TOKENS` and `COPILOT_PROVIDER_MAX_OUTPUT_TOKENS` as shared limits when set. `maxOutputTokens` has the same meaning in both clients. `maxInputTokens` and the CLI's `MAX_PROMPT_TOKENS` are operationally equivalent input budgets, but are not guaranteed to count exactly the same tokens because each client may account for system instructions, tools, and protocol overhead differently. If omitted, the setup scripts use conservative examples (`128000` and `16384`); limits are not discovered automatically from Foundry. Set the CLI variables in `.env` to the deployed model's actual limits. The values must fit within the model's context window, and the setup scripts validate that both are positive integers.

After running the script, reload or restart VS Code and select the Foundry model again. VS Code will prompt for the key referenced by the generated `${input:...}` value. Copy the current value of `BYOK_API_KEY` from `.env` into that prompt. The key is then stored separately in VS Code Secret Storage, not in `chatLanguageModels.json`. `BYOK_API_KEY` is not automatically imported, and setting it at the Windows user-environment level does not satisfy the VS Code prompt. If a direct request with the current `.env` key succeeds but VS Code still returns `401`, the saved Custom Endpoint key is stale or incorrect: remove or reconfigure the provider through the VS Code Language Models UI, enter the current Foundry resource key again, reload VS Code, and select the model again.

## GitHub Copilot app

The GitHub Copilot app supports BYOK providers through **Settings → Model providers**. Follow the [official app documentation](https://docs.github.com/en/copilot/how-tos/github-copilot-app/use-byok-models) to add the provider, base URL, wire API, API key, and any custom headers.

The app configuration is separate from this script:

- The app does not consume the `COPILOT_*` environment variables or VS Code's `chatLanguageModels.json`.
- Provider credentials are stored in the operating system credential store.
- GitHub does not document a file format, command, or public API for importing app providers.

The public [`github/app`](https://github.com/github/app) repository contains release and documentation material, not the app implementation. Although the installed app has private internal provider storage for multiple providers and models, editing that storage or automating the UI would be version-dependent and unsafe for API-key handling. This project therefore leaves Copilot app configuration as a manual step.

## Copilot CLI custom-model warning

### Identify the base model explicitly (recommended)

Foundry deployment names are frequently custom names and are not necessarily
present in Copilot CLI's built-in model catalog. Put the compatible catalog/base
model ID in `.env` as `COPILOT_PROVIDER_MODEL_ID`, for example:

```dotenv
BYOK_MODELS=my-gpt-deployment
COPILOT_PROVIDER_MODEL_ID=gpt-5.4
```

`BYOK_MODELS` contains the deployment name sent to Foundry. `COPILOT_PROVIDER_MODEL_ID`
describes the compatible base model to Copilot CLI so it can identify the model
family and use its built-in context and output defaults. These values are
normally different: the first is the wire model/deployment name, while the
second is the catalog identity. The setup scripts copy `COPILOT_PROVIDER_MODEL_ID`
from `.env` to the user environment automatically.

When the deployment name is already recognized by Copilot CLI, this setting is
optional. When it is not recognized, setting the compatible base-model ID is
preferred to manually setting token limits.

If Copilot CLI prints a message such as:

```text
Model "dep-gpt-5.6-sol" is not in the built-in catalog.
Using defaults for: prompt tokens (COPILOT_PROVIDER_MAX_PROMPT_TOKENS),
output tokens (COPILOT_PROVIDER_MAX_OUTPUT_TOKENS).
```

the deployment name is not recognized by Copilot CLI's built-in model catalog. Copilot CLI can still use the model, but it cannot infer its model defaults from the deployment name. This is not, by itself, a provider or authentication failure. First set `COPILOT_PROVIDER_MODEL_ID` to the genuinely compatible catalog/base model and rerun the setup script.

Only if no compatible catalog ID is available, set the actual Foundry limits before starting Copilot CLI. The prompt and output limits together must fit within the model's context window:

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

If the deployment name differs from a recognized compatible base model, `COPILOT_PROVIDER_MODEL_ID` separates the catalog identity from the model name sent to Foundry. `COPILOT_PROVIDER_WIRE_MODEL` is only needed for an advanced configuration where the wire model must be overridden independently:

```powershell
$env:COPILOT_PROVIDER_MODEL_ID = "<recognized-compatible-base-model>"
$env:COPILOT_PROVIDER_WIRE_MODEL = "dep-gpt-5.6-sol"
```

Only set `COPILOT_PROVIDER_MODEL_ID` when the base model is genuinely compatible. Do not use it as an arbitrary label.

### GPT models: prefer the Responses API

Copilot CLI defaults `COPILOT_PROVIDER_WIRE_API` to `completions`, which uses the older OpenAI Chat Completions protocol for compatibility with providers that do not implement Responses. For GPT-5-series deployments, the Responses API is recommended because it enables the model's full reasoning, tool-calling, and model-specific capabilities. Set it explicitly when the endpoint supports Responses:

```dotenv
COPILOT_PROVIDER_MODEL_ID=gpt-5.4
COPILOT_PROVIDER_WIRE_MODEL=my-gpt-deployment
COPILOT_PROVIDER_WIRE_API=responses
```

`COPILOT_PROVIDER_WIRE_MODEL` must be the actual deployment name expected by the provider; `COPILOT_PROVIDER_MODEL_ID` is the compatible catalog identity. If the endpoint only supports Chat Completions, leave `COPILOT_PROVIDER_WIRE_API` unset and use the default `completions` protocol. A GPT model ID alone does not automatically select Responses. `COPILOT_PROVIDER_MAX_PROMPT_TOKENS` and `COPILOT_PROVIDER_MAX_OUTPUT_TOKENS` are fallback overrides, not normally required when `COPILOT_PROVIDER_MODEL_ID` identifies a compatible base model. Optional provider settings can be added to `.env`; the setup scripts copy supported non-empty `COPILOT_PROVIDER_*` values to the user environment. Run `copilot help providers` for the complete provider configuration reference.

### `400 Missing required query parameter: api-version`

This error is usually an endpoint mismatch, not a missing setting in the current `.env`.

The OpenAI-compatible Foundry v1 route does **not** require `api-version`. A failing CLI log may reveal that the process is actually using a project URL such as:

```text
https://<resource>.services.ai.azure.com/api/projects/<project>
```

Copilot CLI sends OpenAI Chat Completions or Responses requests, so that Foundry project API route is incompatible. Use the resource inference URL instead:

```text
https://<resource>.services.ai.azure.com/openai/v1
```

Then run `python setup-byok.py set`, close existing Copilot CLI processes, open a new terminal, and start a new CLI process. Environment variables are inherited at process startup; changing user-level variables does not update already-running CLI instances or terminals. Do not add `api-version` to the `/openai/v1` URL, and do not switch this configuration to the `azure` provider type just because the service is hosted on Azure.
