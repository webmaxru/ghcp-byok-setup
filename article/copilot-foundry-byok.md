# One Foundry Model, Three Copilot Surfaces: The BYOK Details That Matter

*How I connected a model deployed in Microsoft Foundry to VS Code, GitHub Copilot CLI, and the GitHub Copilot app--and why the same endpoint, key, and model name still require three different configurations.*

> Last validated: August 6, 2026. Several BYOK capabilities described here are in public preview and can change.

I expected this experiment to take ten minutes.

I consider myself an advanced user of both Microsoft Foundry (formerly Azure AI Foundry) and GitHub Copilot, so the plan looked straightforward: deploy a model, copy its endpoint and key, and point Copilot at it. Instead, I found three clients with three configuration stores, two meanings of "model ID," multiple valid-looking endpoint shapes, different credential behavior, and one especially important difference in routing semantics.

None of those details is individually difficult. The friction lives in the whitespace between otherwise useful Foundry, VS Code, GitHub, and client-specific documentation. That experiment became the [`ghcp-byok-setup`](https://github.com/webmaxru/ghcp-byok-setup) repository and this article.

The short version is that local BYOK is not one Copilot setting:

| Surface | Configuration lives in | Credential handling | Model-picker behavior |
| --- | --- | --- | --- |
| VS Code | Language Models editor and `chatLanguageModels.json` | Secret input referenced from JSON | Custom and GitHub-hosted models coexist |
| Copilot CLI | `COPILOT_PROVIDER_*` environment variables | Environment or shell profile | Setting a provider is a full routing switch |
| GitHub Copilot app | **Settings > Model providers** | Operating-system credential store | Custom and GitHub-hosted models coexist |

That distinction explains most of the surprises.

> **Image placeholder - Figure 1: Three local BYOK paths**
>
> Create a diagram showing Foundry on the right and three direct client-side paths from VS Code, Copilot CLI, and the GitHub Copilot app. Label each path with its configuration store and show that the API key remains local.
>
> Suggested file: `article/images/local-byok-three-surfaces.png`

## First, be precise about what "custom model" means

In GitHub's BYOK documentation, a custom model is any model reached through a provider configuration you supply. It can be a standard catalog model, a partner model, a fine-tuned model, or a model behind an OpenAI-compatible gateway. It does not have to mean "a model I trained."

Foundry adds another layer of naming. A **deployment** is the callable alias for a model and its version, capacity, content-filter configuration, and rate limits. Requests send the deployment name in the `model` field. That deployment name may not match the model's catalog identifier.

For example:

```text
Catalog model ID:  gpt-5.4
Deployment name:   dep-gpt-5.4-coding
```

Foundry needs `dep-gpt-5.4-coding` on the wire. Copilot CLI, however, can use `gpt-5.4` internally to choose model-specific prompting and token limits. Keeping those identities separate becomes useful later.

## The endpoint is a protocol contract, not just a URL

The most common setup error is copying the right hostname at the wrong abstraction layer. For a current Foundry resource, these values are related but not interchangeable:

| Value | Example |
| --- | --- |
| Resource host | `https://contoso-ai.openai.azure.com` |
| OpenAI v1 base URL | `https://contoso-ai.openai.azure.com/openai/v1/` |
| Chat Completions URL | `https://contoso-ai.openai.azure.com/openai/v1/chat/completions` |
| Responses URL | `https://contoso-ai.openai.azure.com/openai/v1/responses` |

Microsoft's [Foundry endpoint documentation](https://learn.microsoft.com/azure/foundry/foundry-models/concepts/endpoints) explains the deployment model and current versionless API. The [Azure OpenAI v1 API guide](https://learn.microsoft.com/azure/foundry/openai/api-version-lifecycle) documents the `/openai/v1/` route and the move away from dated `api-version` query parameters.

Different clients expect different layers:

- The repository accepts the **resource host** as `BYOK_BASE_URL`.
- It writes the full Chat Completions URL into VS Code.
- It gives Copilot CLI the resource host and selects the CLI's `azure` provider, which constructs the wire path.
- The Copilot app asks for provider-specific values in its UI.

Before involving Copilot, verify that the deployment itself works. At minimum, confirm:

1. The deployment name is accepted in the request's `model` field.
2. Streaming works.
3. Tool or function calling works.
4. The context and output limits are known.
5. The chosen API--Chat Completions or Responses--is supported by that deployment.

Copilot CLI requires streaming and tool calling and recommends a context window of at least 128K tokens. A model can be excellent in a playground and still be unsuitable for an agent harness if it cannot emit tool calls reliably.

> **Image placeholder - Figure 2: Foundry deployment details**
>
> Capture the Foundry deployment details page with the resource endpoint and deployment name visible. Redact the API key, subscription ID, tenant ID, and any internal resource names before publication.
>
> Suggested file: `article/images/foundry-deployment-details.png`

## What the repository automates

The repository deliberately targets **individual, local BYOK**. Start by creating a local `.env`:

```dotenv
BYOK_BASE_URL=https://<resource>.openai.azure.com
BYOK_MODELS=<deployment-name>,<optional-second-deployment>
BYOK_API_KEY=<api-key>
BYOK_DISPLAY_NAME="Foundry BYOK"
```

Then run:

```powershell
python setup-byok.py set
```

Use `python3` on macOS or Linux, or `py` on Windows if that is your Python launcher.

The script:

- configures user-level variables for Copilot CLI;
- updates stable and Insiders VS Code `chatLanguageModels.json` files;
- backs up an existing VS Code model file to `chatLanguageModels.json.bak`;
- exposes every entry in `BYOK_MODELS` to VS Code;
- selects the first entry as Copilot CLI's active model.

On Windows, the CLI values are stored in the current user's environment. On macOS and Linux, the script adds a managed block to existing shell profiles and sources the repository's `.env`. The `.env` is ignored by Git, but it still contains a powerful resource key: protect the working copy accordingly.

After setup, restart terminals and VS Code. Process environments are snapshots; an already-running process does not automatically see a newly persisted variable. The Copilot app is configured separately and does not consume these changes.

## Surface 1: VS Code adds a provider

VS Code has the richest local BYOK experience of the three surfaces. Open the model picker, select **Manage Language Models**, then use **Add Models**. You can choose a built-in Azure provider, a provider extension, or **Custom Endpoint**.

The repository uses the Custom Endpoint format because it is explicit and portable. It generates a provider similar to this:

```json
[
  {
    "name": "Foundry BYOK",
    "vendor": "customendpoint",
    "apiKey": "${input:foundryByokApiKey}",
    "apiType": "chat-completions",
    "models": [
      {
        "id": "dep-gpt-5.4-coding",
        "name": "dep-gpt-5.4-coding",
        "url": "https://contoso-ai.openai.azure.com/openai/v1/chat/completions",
        "toolCalling": true,
        "maxInputTokens": 128000,
        "maxOutputTokens": 16384
      }
    ]
  }
]
```

The key is not written into this JSON. `${input:foundryByokApiKey}` tells VS Code to prompt for it and keep the secret separately. Do not replace that reference with a literal key.

Three VS Code-specific details matter:

1. **BYOK extends the picker.** It does not replace GitHub's hosted model provider. You can switch between them per chat.
2. **Agent models need tools.** If `toolCalling` is false--or the endpoint does not actually implement tool calling--the model will not be useful for agent workflows and might not appear where expected.
3. **BYOK is not every AI feature.** The current VS Code documentation says local BYOK applies to chat and utility tasks. Semantic search, inline code completion, embeddings-backed features, and some other capabilities can still require GitHub sign-in or GitHub-hosted services.

VS Code also supports `responses` and `messages` as custom endpoint API types. The repository defaults to Chat Completions because it is the broadest common contract across the target surfaces. If your model performs best through Responses, change both `apiType` and the URL; changing only one creates a deceptively valid-looking configuration that fails at runtime.

The canonical reference is [AI language models in VS Code](https://code.visualstudio.com/docs/agent-customization/language-models), especially [Bring your own language model key](https://code.visualstudio.com/docs/agent-customization/language-models#_bring-your-own-language-model-key) and [Add a custom endpoint model](https://code.visualstudio.com/docs/agent-customization/language-models#_add-a-custom-endpoint-model).

> **Image placeholder - Figure 3: VS Code Language Models editor**
>
> Capture **Chat: Manage Language Models** with the `Foundry BYOK` group expanded and one deployment visible. Do not include the API-key prompt or any real resource hostname.
>
> Suggested file: `article/images/vscode-foundry-model-picker.png`

## Surface 2: Copilot CLI switches providers

Copilot CLI looks similar because it also has a model selector, but the routing behavior is fundamentally different.

The current setup uses:

```text
COPILOT_PROVIDER_BASE_URL=https://contoso-ai.openai.azure.com
COPILOT_PROVIDER_TYPE=azure
COPILOT_PROVIDER_API_KEY=...
COPILOT_MODEL=dep-gpt-5.4-coding
```

`COPILOT_PROVIDER_BASE_URL` activates BYOK mode. Once it is set, Copilot CLI is no longer adding a model to GitHub's provider; it is replacing GitHub-hosted routing for that process. `COPILOT_MODEL` and `--model` choose a model **inside the active custom provider**. They do not switch the CLI back to GitHub-hosted models.

This is why the repository provides a clear action:

```powershell
python setup-byok.py clear
```

Open a new shell afterward. The script intentionally leaves VS Code's provider file untouched because VS Code can safely keep both providers available.

Copilot CLI supports one active wire model per process, so the setup script uses the first item in `BYOK_MODELS`. To test another deployment, start a process with a different `COPILOT_MODEL` or `--model` value.

### Trust the help shipped with your CLI

Run this before debugging endpoint paths:

```text
copilot help providers
```

This command documents the contract implemented by the installed CLI, including provider URL semantics, authentication headers, Responses support, and optional model metadata. That matters during a preview: the web documentation and a newer or older installed binary can briefly describe different Azure URL shapes. The repository targets the current versionless Azure provider behavior, where the base URL is the resource host.

The online reference is [Using your own LLM models in GitHub Copilot CLI](https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/use-byok-models).

### Deployment names and token-limit warnings

If a deployment name is not in Copilot CLI's built-in model catalog, the CLI cannot infer the model's context window or prompting strategy. The model may still work; the warning is not automatically an authentication or provider failure.

Set explicit limits when necessary:

```powershell
$env:COPILOT_PROVIDER_MAX_PROMPT_TOKENS = "112000"
$env:COPILOT_PROVIDER_MAX_OUTPUT_TOKENS = "16000"
```

The two values must fit within the deployment's context window. For a deployment alias that maps to a known compatible base model, separate the internal identity from the wire identity:

```powershell
$env:COPILOT_PROVIDER_MODEL_ID = "gpt-5.4"
$env:COPILOT_PROVIDER_WIRE_MODEL = "dep-gpt-5.4-coding"
```

Only claim a known model identity when the deployment is genuinely compatible. Otherwise Copilot can apply the wrong tool or prompting assumptions.

#### A real GPT-5.6 Luna investigation

This distinction became important while configuring a custom Microsoft Foundry
deployment based on GPT-5.6 Luna. The deployment alias was not a useful
`COPILOT_PROVIDER_MODEL_ID`, so I tried the apparent catalog-style identifier
`gpt-5.6-luna`. Copilot CLI still reported:

```text
Model "gpt-5.6-luna" is not in the built-in catalog.
Using defaults for: prompt tokens (COPILOT_PROVIDER_MAX_PROMPT_TOKENS),
output tokens (COPILOT_PROVIDER_MAX_OUTPUT_TOKENS).
```

The lesson was that seeing a model name in a picker, an internal CLI bundle, or
an external model list does not prove that the installed CLI accepts it as a
BYOK catalog identity. There is also no documented public mapping that turns a
custom Luna deployment into a different accepted base-model ID. The warning is
about missing built-in metadata, not necessarily about the deployment or
authentication.

For testing, `gpt-5.4` was recognized by the installed CLI. It is appropriate
only when the Foundry deployment is genuinely compatible with GPT-5.4; it must
not be used merely to suppress the warning for a different model family. The
safe Luna configuration is to keep the deployment name as the wire model and
provide the deployment's actual token limits explicitly:

```dotenv
BYOK_MODELS=my-gpt-5.6-luna-deployment
COPILOT_PROVIDER_WIRE_MODEL=my-gpt-5.6-luna-deployment
COPILOT_PROVIDER_MAX_PROMPT_TOKENS=112000
COPILOT_PROVIDER_MAX_OUTPUT_TOKENS=16000
```

Use the actual limits from the deployed model documentation; the numbers above
are examples. If the endpoint supports the Responses API, also set
`COPILOT_PROVIDER_WIRE_API=responses`. A custom deployment name and a
catalog/base-model identity are separate concepts, and a warning alone should
not be treated as evidence that the model cannot be used.

For a GPT-5-family deployment that supports the Responses API:

```powershell
$env:COPILOT_PROVIDER_WIRE_API = "responses"
```

The default is Chat Completions. Again, `copilot help providers` is the authoritative reference for the installed version.

> **Image placeholder - Figure 4: Copilot CLI in BYOK mode**
>
> Capture a clean terminal showing `copilot help providers` or a new Copilot CLI session using a redacted Foundry deployment name. Avoid prompts containing proprietary source code.
>
> Suggested file: `article/images/copilot-cli-byok.png`

## Surface 3: the GitHub Copilot app owns its configuration

The GitHub Copilot app supports OpenAI, Azure OpenAI, Microsoft Foundry, Anthropic, Ollama, Foundry Local, LM Studio, and generic OpenAI-compatible endpoints. Configure it from:

**Settings > Model providers > Add provider**

Enter the provider-specific base URL, API or wire type, model, key, and any required custom headers. The models then appear beside GitHub-hosted models in the app's picker.

The app does not read `COPILOT_PROVIDER_*`, and it does not import VS Code's `chatLanguageModels.json`. Its provider credentials live in the operating-system credential store and are never displayed again in the UI.

That separate storage boundary is why this repository does not automate the app. GitHub does not currently document a provider-import file, CLI, or public API for this local configuration. Editing private application state would be version-dependent, and automating secret entry through UI scripting would be a poor security tradeoff. The manual step is intentional.

You must sign in with a GitHub account to use the app, but the [GitHub Copilot app BYOK documentation](https://docs.github.com/en/copilot/how-tos/github-copilot-app/use-byok-models) says a Copilot plan is not required when you use only your own provider. If you do have a plan, both provider types can coexist.

> **Image placeholder - Figure 5: GitHub Copilot app provider settings**
>
> Capture **Settings > Model providers > Add provider** with **Microsoft Foundry** selected. Use placeholder values and ensure no key, tenant, organization, or recent-session data is visible.
>
> Suggested file: `article/images/copilot-app-model-provider.png`

## A practical compatibility checklist

When an endpoint works in a playground but fails in Copilot, debug the integration in layers:

| Symptom | Likely cause | What to inspect |
| --- | --- | --- |
| `404` or route-not-found | Resource host, v1 base, and full API URL were mixed | Final request path and selected API type |
| `401` or `403` | Wrong key, header, provider type, or resource | Provider-specific authentication behavior |
| Model chats but agent fails | Missing or unreliable tool calling | Model capability and `toolCalling` metadata |
| Streaming error | Endpoint buffers or does not implement streaming | Direct streaming request outside Copilot |
| Unknown-model warning in CLI | Deployment alias is absent from CLI's catalog | Explicit limits and optional model/wire IDs |
| `--model` does not restore hosted models | CLI is still in BYOK provider mode | Clear `COPILOT_PROVIDER_BASE_URL`, then start a new shell |
| Model is missing in VS Code | No tool support, stale process, hidden model, or restricted workspace | Language Models editor, restart, and workspace trust |
| App does not see the VS Code/CLI provider | The app has an independent store | Add the provider in app settings |

Also test the actual agent workload. Tool schemas, parallel tool calls, long conversations, reasoning tokens, and large repository context exercise the endpoint very differently from a one-turn "hello world."

## Security: local convenience has a cost

The three surfaces do not offer identical secret handling:

- VS Code uses an input-variable reference rather than storing the literal key in `chatLanguageModels.json`.
- The GitHub Copilot app stores provider credentials in the OS credential store.
- Copilot CLI receives the key through the process environment; this repository persists it in the user's environment on Windows or sources a gitignored `.env` from shell profiles on macOS and Linux.

The CLI approach is convenient for a personal workstation, but it exposes the key to processes running as that user. Use a dedicated key, rotate it, avoid shared machines, and apply the least privilege available. Foundry's documentation notes that resource API keys are broad and recommends Microsoft Entra ID for production workloads. Static keys are used here because they are the common authentication mechanism supported across all three local surfaces.

BYOK also changes the data path. Your prompts, selected code context, tool outputs, and generated content go to the provider endpoint you configured. Review the provider's networking, logging, retention, content filtering, and regional deployment settings--not just the Copilot client.

## Why enterprise-wide BYOK is not in this repository

GitHub defines two separate mechanisms:

```text
Local BYOK
developer client -----------------> Foundry
                  local API key

Enterprise or organization BYOK
developer client ---> GitHub Copilot API ---> Foundry
                      server-side key
```

With [local BYOK](https://docs.github.com/en/copilot/concepts/models/bring-your-own-key), each client stores its own configuration and sends requests to the provider. The key and model are not shared with other users. Local BYOK can work without a Copilot subscription in supported clients, although enterprise policy can disable it.

With [enterprise BYOK](https://docs.github.com/en/copilot/how-tos/administer-copilot/manage-for-enterprise/enable-custom-models), an enterprise owner adds the provider key and Foundry deployment centrally under Copilot AI controls. The owner enables the model and grants access to all or selected organizations. The model is then **downstreamed as centrally managed availability**: licensed users see it under the enterprise name in supported Copilot Chat, CLI, and IDE model pickers, but the API key is not copied to their machines. Requests are handled server-side through the Copilot API and routed to the configured provider.

An organization owner can instead use [organization-level custom models](https://docs.github.com/en/copilot/how-tos/administer-copilot/manage-for-organization/enable-custom-models), but only after the enterprise owner enables the **Enable custom models** policy. This lets governance remain centralized while delegating provider and model selection to an organization.

That control plane is intentionally outside this repository:

- it requires enterprise or organization owner permissions;
- secrets belong in GitHub's server-side settings, not developer bootstrap files;
- availability is distributed through Copilot policy and licensing;
- users need a Copilot Business or Enterprise license and internet access;
- one centrally configured model can reach many users without per-device keys.

In other words, the local scripts solve workstation plumbing. Enterprise BYOK solves governance, distribution, and shared billing. Trying to combine them would weaken both designs.

> **Image placeholder - Figure 6: Enterprise custom-model distribution**
>
> Capture or draw the enterprise flow: enterprise AI controls, model enabled for selected organizations, model visible under the enterprise name in a client picker, and the provider key retained server-side.
>
> Suggested file: `article/images/enterprise-byok-distribution.png`

## Documentation map

These are the first-party references I used to reconcile the behavior:

### GitHub Copilot

- [Bring your own key for GitHub Copilot](https://docs.github.com/en/copilot/concepts/models/bring-your-own-key) - local versus enterprise architecture and supported clients
- [Using your own LLM models in GitHub Copilot CLI](https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/use-byok-models) - provider variables, requirements, and offline mode
- [Using your own LLM models in the GitHub Copilot app](https://docs.github.com/en/copilot/how-tos/github-copilot-app/use-byok-models) - supported providers and credential storage
- [Enabling custom models for GitHub Copilot in your enterprise](https://docs.github.com/en/copilot/how-tos/administer-copilot/manage-for-enterprise/enable-custom-models) - central keys, models, and organization access
- [Enabling custom models for GitHub Copilot in your organization](https://docs.github.com/en/copilot/how-tos/administer-copilot/manage-for-organization/enable-custom-models) - delegated organization configuration
- [Copilot feature matrix](https://docs.github.com/en/copilot/reference/copilot-feature-matrix) - current BYOK availability across IDEs

### Visual Studio Code

- [AI language models in VS Code](https://code.visualstudio.com/docs/agent-customization/language-models)
- [Bring your own language model key](https://code.visualstudio.com/docs/agent-customization/language-models#_bring-your-own-language-model-key)
- [Add a custom endpoint model](https://code.visualstudio.com/docs/agent-customization/language-models#_add-a-custom-endpoint-model)

### Microsoft Foundry

- [Endpoints for Microsoft Foundry Models](https://learn.microsoft.com/azure/foundry/foundry-models/concepts/endpoints)
- [Add and configure model deployments](https://learn.microsoft.com/azure/foundry/foundry-models/how-to/create-model-deployments)
- [Azure OpenAI in Microsoft Foundry Models v1 API](https://learn.microsoft.com/azure/foundry/openai/api-version-lifecycle)
- [Overview of Microsoft Foundry Models](https://learn.microsoft.com/azure/foundry/concepts/foundry-models-overview)

## The lesson

The hard part of BYOK is not supplying a key. It is matching four contracts at once: endpoint shape, authentication, model identity, and agent capabilities. Copilot's surfaces then wrap those contracts differently because they have different product boundaries.

Once I stopped treating "Copilot" as one client, the behavior made sense:

- VS Code extends a model registry.
- Copilot CLI selects a routing provider for a process.
- The GitHub Copilot app maintains its own secure provider store.
- Enterprise BYOK publishes a server-side model catalog downstream through policy.

That mental model is more durable than any single settings screenshot--and it is the reason the repository exists.
