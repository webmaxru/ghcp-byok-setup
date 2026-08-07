# End-to-end Microsoft Foundry custom-model guide

This guide starts with an empty Azure subscription and ends with a Microsoft Foundry model available in GitHub Copilot CLI, VS Code, and the GitHub Copilot app through bring-your-own-key (BYOK) configuration.

> [!IMPORTANT]
> This repository configures an existing model deployment; it does not create Azure resources or deploy models. Model inference and provisioned capacity can incur Azure charges. Review the model's pricing, quota, data residency, and publisher terms before deployment.

## What you will create

The completed setup has these parts:

1. A **Foundry resource**, which owns the inference endpoint, keys, quota, and model deployments.
2. A **Foundry project**, which organizes work on that resource.
3. One or more **model deployments**. A deployment name is the value clients send as `model`.
4. Local BYOK configuration for the supported Copilot clients.

Keep these two URLs separate:

| URL | Example | Use |
| --- | --- | --- |
| Project endpoint | `https://<resource>.services.ai.azure.com/api/projects/<project>` | Foundry project SDK and project operations |
| OpenAI-compatible inference base URL | `https://<resource>.services.ai.azure.com/openai/v1` | This repository and model inference |

The project endpoint is **not** a model inference endpoint. Do not put `/api/projects/<project>` in `BYOK_BASE_URL`, and do not add an `api-version` query parameter to the `/openai/v1` URL.

## 1. Check prerequisites and permissions

You need:

- An Azure account with an active subscription.
- Permission to create a Foundry resource and project, such as **Foundry Account Owner** or **Foundry Owner** on the target subscription or resource group.
- **Cognitive Services Contributor**, or equivalent deployment permissions, on the Foundry resource to deploy models.
- Permission to accept Azure Marketplace terms if you choose a partner or community model.
- Python 3.8 or later to run the cross-platform setup script.
- The target clients installed: GitHub Copilot CLI, VS Code/VS Code Insiders, or the GitHub Copilot app.

For an organization-managed subscription, confirm the permitted regions, resource names, network restrictions, private endpoint requirements, cost tags, and model publishers before continuing. A model must be available in the resource's region and your subscription must have sufficient per-model, per-region quota.

## 2. Create a Foundry project

These steps use the current Foundry portal rather than Foundry (classic).

1. Sign in at [Microsoft Foundry](https://ai.azure.com/).
2. Make sure the **New Foundry** toggle is on.
3. Select the current project name in the upper-left, then select **Create new project**.
4. Enter a project name.
5. Open **Advanced options** and select:
   - The Azure subscription.
   - An existing resource group, or a new resource group dedicated to this setup.
   - A region that supports the models you intend to deploy.
6. Select **Create project** and wait for provisioning to complete.

The portal creates both the Foundry project and its parent Foundry resource when needed. If a platform team already created a Foundry resource, it can instead add a project under that resource from **Operate** > **Admin** > the parent resource > **Add project**. Deployments, networking, and quota are shared at the parent-resource level.

For repeatable provisioning, Microsoft also documents [Azure CLI and SDK project creation](https://learn.microsoft.com/azure/foundry/how-to/create-projects).

### Optional: grant team access

For users who only need to build and test, assign the least-privileged **Foundry User** role:

1. Select **Operate** > **Admin**.
2. Select the project.
3. Select **Add user**.
4. Add a Microsoft Entra user or, preferably, a security group.

Deployment management requires additional permissions, such as **Cognitive Services Contributor**, on the parent Foundry resource. Role names are undergoing a rename from their former Azure AI names, so both names might temporarily appear in Azure interfaces.

## 3. Choose and deploy a model

Copilot agent workflows require more than basic text generation. Choose a chat model that supports:

- OpenAI-compatible Chat Completions or Responses on the Foundry v1 endpoint.
- Streaming.
- Tool/function calling.
- A context window and output limit suitable for coding tasks.

A model without streaming or tool calling might work in a simple playground prompt but will not reliably support Copilot agent workflows.

1. In Foundry, select **Discover** in the upper-right, then **Models**.
2. Open a model card and review:
   - Supported regions and deployment types.
   - Context and output-token limits.
   - Tool-calling and streaming support.
   - Pricing, publisher, license, and data-residency information.
3. Select **Deploy** > **Custom settings**.
4. If prompted for a partner/community model, review and accept the Azure Marketplace terms.
5. Choose a deployment type and allocate capacity within your available quota.
6. Enter a stable, recognizable **deployment name**, then select **Deploy**.
7. Wait until the deployment status is **Succeeded**.

Record the deployment name exactly, including capitalization. The deployment name—not necessarily the catalog model name—is what belongs in `BYOK_MODELS` and is sent in the API's `model` field.

Repeat these steps for each model you want VS Code to expose. Copilot CLI uses the first model in `BYOK_MODELS` as its default.

## 4. Test the deployment in Foundry

Test the model before changing any local client configuration:

1. Select **Build** > **Models**.
2. Open the deployment.
3. In the playground, send a basic prompt and confirm a response is returned.
4. If the playground supports tools for this model, test a tool/function call as well.
5. Open the **Code** tab or deployment details and confirm which API the model supports:
   - **Responses API** is recommended for compatible Azure OpenAI and Foundry models sold by Azure.
   - **Chat Completions** is required for models that do not support Responses.

If the deployment fails in the playground, fix its quota, region, marketplace subscription, content filter, or deployment status before proceeding.

## 5. Collect the inference values

From the deployment detail page, record:

- **Deployment name**: for example, `my-gpt-deployment`.
- **Resource inference endpoint**: use either supported resource host and append `/openai/v1`:
  - `https://<resource>.services.ai.azure.com/openai/v1`
  - `https://<resource>.openai.azure.com/openai/v1`
- **Resource API key**: copy a key from the deployment/resource **Keys and Endpoint** view.

Do not copy the project endpoint shown on the project home page. A URL containing `/api/projects/` addresses project operations and produces errors such as `400 Missing required query parameter: api-version` when an OpenAI-compatible client sends inference requests to it.

API keys grant broad access to the resource. Store the key only in the ignored `.env` file or an operating-system credential store, never in source control, terminal history, screenshots, or documentation. Rotate it if exposed. Microsoft recommends Microsoft Entra ID for production applications, but these local BYOK client configurations require an API key.

## 6. Verify the v1 endpoint directly

A direct request isolates Foundry deployment problems from client configuration problems. The following PowerShell example keeps the key out of the command text:

```powershell
$baseUrl = "https://<resource>.services.ai.azure.com/openai/v1"
$deployment = "<deployment-name>"
$apiKey = Read-Host "Foundry API key" -AsSecureString
$key = [System.Net.NetworkCredential]::new("", $apiKey).Password

$headers = @{ Authorization = "Bearer $key" }
$body = @{
    model = $deployment
    messages = @(@{ role = "user"; content = "Reply with: endpoint works" })
    max_tokens = 32
} | ConvertTo-Json -Depth 5

Invoke-RestMethod `
    -Uri "$baseUrl/chat/completions" `
    -Method Post `
    -Headers $headers `
    -ContentType "application/json" `
    -Body $body
Remove-Variable key
```

On macOS or Linux:

```bash
FOUNDRY_BASE_URL="https://<resource>.services.ai.azure.com/openai/v1"
read -rsp "Foundry API key: " FOUNDRY_API_KEY; echo
curl "$FOUNDRY_BASE_URL/chat/completions" \
  -H "Authorization: Bearer $FOUNDRY_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{
    "model": "<deployment-name>",
    "messages": [{"role": "user", "content": "Reply with: endpoint works"}],
    "max_tokens": 32
  }'
unset FOUNDRY_API_KEY
```

A `200` response confirms the endpoint, key, deployment name, and Chat Completions compatibility. If the model supports only Responses, test `POST $baseUrl/responses` with an `input` field instead and configure Responses in step 7.

## 7. Configure this repository

Clone this repository, enter its directory, and create your private environment file:

```powershell
git clone https://github.com/webmaxru/ghcp-byok-setup.git
Set-Location ghcp-byok-setup
Copy-Item .env.example .env
```

On macOS or Linux:

```bash
git clone https://github.com/webmaxru/ghcp-byok-setup.git
cd ghcp-byok-setup
cp .env.example .env
```

Edit `.env`:

```dotenv
BYOK_BASE_URL=https://<resource>.services.ai.azure.com/openai/v1
BYOK_MODELS=<deployment-name>,<optional-second-deployment>
BYOK_API_KEY=<resource-api-key>
BYOK_DISPLAY_NAME="Foundry BYOK"
```

Rules for these values:

- Include `/openai/v1` in `BYOK_BASE_URL`, with no deployment path, project path, or `api-version` query.
- Put deployment names—not model catalog IDs—in `BYOK_MODELS`, separated by commas.
- Put the preferred Copilot CLI model first.
- Quote values containing spaces or shell-special characters.

For GPT-5-series deployments, prefer the Responses API when the endpoint supports it. Copilot CLI defaults `COPILOT_PROVIDER_WIRE_API` to `completions` for compatibility; a GPT model ID does not automatically switch protocols. The setup script uses this same setting when generating VS Code configuration: `responses` produces `apiType: "responses"` and a `/responses` URL; otherwise it generates the default Chat Completions configuration. Set:

```dotenv
COPILOT_PROVIDER_WIRE_API=responses
```

Leave it unset for endpoints that only support Chat Completions. For a deployment name not known to Copilot CLI's built-in catalog, first set the compatible base-model/catalog ID. This is the recommended configuration:

```dotenv
BYOK_MODELS=<foundry-deployment-name>
COPILOT_PROVIDER_MODEL_ID=<recognized-compatible-base-model>
```

`BYOK_MODELS` is the deployment name sent to Foundry. `COPILOT_PROVIDER_MODEL_ID` is the compatible catalog identity used by Copilot CLI to identify the model family and obtain its built-in defaults. They are commonly different values. Set the actual limits from the model card/deployment documentation only when no compatible catalog ID is available:

```dotenv
COPILOT_PROVIDER_MAX_PROMPT_TOKENS=112000
COPILOT_PROVIDER_MAX_OUTPUT_TOKENS=16000
```

These are examples, not universal values. The prompt and output limits together must fit within the deployed model's context window. The same variables are also used to populate VS Code metadata: `COPILOT_PROVIDER_MAX_OUTPUT_TOKENS` maps directly to `maxOutputTokens`, while `COPILOT_PROVIDER_MAX_PROMPT_TOKENS` is used as the corresponding `maxInputTokens` budget. The two clients may count system instructions, tools, and protocol overhead differently, so treat the input value as a shared operational limit rather than an exact token-count equivalence. The setup scripts use conservative defaults only when these variables are omitted. See [Copilot CLI custom-model settings](README.md#copilot-cli-custom-model-warning) for the base-model identity and optional wire-model settings.

## 8. Apply the local configuration

Run the cross-platform script:

```powershell
python setup-byok.py set
```

Use `py setup-byok.py set` if `py` is the Windows launcher, or `python3 setup-byok.py set` on systems where Python 3 uses that command.

The script:

- Sets the Copilot CLI provider environment variables.
- Selects the first deployment as the CLI's default model.
- Adds all deployments to VS Code and VS Code Insiders.
- Backs up an existing `chatLanguageModels.json` as `chatLanguageModels.json.bak` before updating it.

On Windows, values are written to the current user's environment. On macOS/Linux, a managed shell-profile block sources `.env`, so the key is not copied into the profile itself.

Close all existing terminal, Copilot CLI, VS Code, and VS Code Insiders processes, then open new ones. Existing processes do not receive user-environment changes.

## 9. Verify each client

### GitHub Copilot CLI

1. Start a new terminal and launch Copilot CLI.
2. Confirm it reports or selects the expected first deployment.
3. Ask it to explain a small local file, then try a task that requires a tool call.

While `COPILOT_PROVIDER_BASE_URL` is set, BYOK is a routing switch for Copilot CLI: GitHub-hosted built-in models are not available to that CLI process. Model options select deployments within the active Foundry provider.

A warning that a custom deployment is not in the built-in catalog is not an authentication failure. Configure the model's token limits in `.env` as described above. Run `copilot help providers` for the installed CLI's current provider options.

### VS Code and VS Code Insiders

1. Restart the application.
2. Open Copilot Chat and its model picker.
3. Select the model under the **Foundry BYOK** provider (or your custom display name).
4. When VS Code prompts for the provider key, paste the current value of `BYOK_API_KEY` from `.env`.
5. Test chat, streaming, and an agent/tool operation.

The key prompt is intentional and required. VS Code stores the secret through its input-variable flow and encrypted Secret Storage instead of writing it into `chatLanguageModels.json`. VS Code does not import `BYOK_API_KEY` from `.env`, Windows user environment variables, or the Copilot CLI environment. The setup script can create the provider and model entries, but it cannot populate VS Code's secret programmatically through a supported API. All deployments from `BYOK_MODELS` should appear.

### GitHub Copilot app

The app is configured separately and does not read this repository's environment variables or VS Code file:

1. Open the GitHub Copilot app.
2. Open **Settings** > **Model providers**.
3. Select **Add provider** and choose **Microsoft Foundry** (or an OpenAI-compatible endpoint if appropriate for the installed app version).
4. Enter a display name, the `/openai/v1` base URL, deployment/model details, API choice, and resource API key requested by the form.
5. Save the provider, choose its model from the model picker, and run a test session.

The app stores provider credentials in the operating-system credential store. See GitHub's [BYOK setup for the Copilot app](https://docs.github.com/en/copilot/how-tos/github-copilot-app/use-byok-models) because this public-preview UI can change.

## 10. Troubleshoot

| Symptom | Likely cause and fix |
| --- | --- |
| `400 Missing required query parameter: api-version` | `BYOK_BASE_URL` points to `/api/projects/<project>`. Replace it with the resource `/openai/v1` URL, rerun setup, and restart the client. Do not add `api-version` to v1. |
| `401` or `403` | Recopy the key from the same Foundry resource as the deployment. Check key access, disabled local authentication, network policy, and key rotation. |
| `404` or model/deployment not found | Use the deployment name exactly—not the catalog model name—and confirm it belongs to the resource in the base URL. |
| `400 Model not supported` on `/responses` | The deployment does not support Responses. Remove `COPILOT_PROVIDER_WIRE_API=responses` and use Chat Completions. |
| `429`, quota exceeded, or rate limited | Reduce concurrency, wait and retry, increase/reallocate TPM, or request quota in the deployment's region. |
| Model works in playground but agent tools fail | Confirm the model supports streaming and tool calling through the selected API. A basic text response is not sufficient. |
| VS Code returns `temperature` unsupported | Regenerate the VS Code model configuration with this script; it sets `modelOptions.temperature` to `1` for GPT-5-family deployments that reject `0.1`. |
| CLI still uses an old URL/key | Fully close CLI processes and terminals, open a new terminal, and rerun setup. Environment is inherited at process start. |
| VS Code model is missing | Restart VS Code, inspect the Language Models editor, and verify `chatLanguageModels.json` is valid. Restore `.bak` if an unrelated provider was damaged. |
| Custom-model token warning | Set the deployment's real prompt/output limits; optionally configure a genuinely compatible catalog identity as documented in the README. |
| Deployment cannot be created | Check model-region availability, subscription quota, deployment type, marketplace permissions, Azure Policy, and the deployment error details. |

To distinguish layers, test in this order: Foundry playground, direct API request, Copilot CLI, then editor/app integration.

## 11. Disable or remove the setup

Clear Copilot CLI environment configuration:

```powershell
python setup-byok.py clear
```

Use the appropriate `py` or `python3` launcher when needed, then restart terminals and applications. The command intentionally leaves VS Code's model files unchanged; remove the **Foundry BYOK** provider in VS Code's Language Models editor if no longer needed. Remove the provider from the GitHub Copilot app separately.

To stop Azure charges and access:

1. Delete unused model deployments from **Build** > **Models**.
2. Rotate the resource key if it was shared or exposed.
3. Delete the project or its parent Foundry resource only after confirming no other projects share its deployments, network configuration, or quota.
4. Remove the local `.env` file if the configuration is retired.

## References

- [Create a project for Microsoft Foundry](https://learn.microsoft.com/azure/foundry/how-to/create-projects)
- [Deploy Microsoft Foundry Models](https://learn.microsoft.com/azure/foundry/foundry-models/how-to/deploy-foundry-models)
- [Endpoints for Microsoft Foundry Models](https://learn.microsoft.com/azure/foundry/foundry-models/concepts/endpoints)
- [Azure OpenAI in Microsoft Foundry Models v1 API](https://learn.microsoft.com/azure/foundry/openai/api-version-lifecycle)
- [Use your own LLM models in the GitHub Copilot app](https://docs.github.com/en/copilot/how-tos/github-copilot-app/use-byok-models)
