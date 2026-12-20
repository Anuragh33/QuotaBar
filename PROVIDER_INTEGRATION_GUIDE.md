# Connecting accounts

Start with [automatic source setup](AUTOMATIC_TRACKING.md) for the OpenAI, Anthropic and Google apps and CLIs. The alternatives below include the older Codex export method.

- **Tavily** — Enter an API key. The [usage report](https://docs.tavily.com/documentation/api-reference/endpoint/usage) includes key usage and may include plan and pay-as-you-go usage for the account. These counters overlap. Avoid adding them together or counting a shared plan once for each key. Only positive reported limits produce remaining percentages.
- **Firecrawl** — Enter a key for the team. [Team credit usage](https://docs.firecrawl.dev/api-reference/endpoint/credit-usage) reports the balance and billing period. QuotaBar shows a percentage against the plan allowance when the balance fits within it. Extra credits can exceed that allowance. The app does not derive spend from this balance.
- **ElevenLabs** — Use a key with permission to [read the subscription](https://elevenlabs.io/docs/api-reference/user/subscription/get). The app reports character usage, base allowance, tier and any returned reset. Usage-based billing can allow additional characters after the base allowance runs out.
- **MiniMax** — Supply an international M Plan or Token Plan key. The [plan usage query](https://platform.minimax.io/docs/m-plan/usage-rules#api-query) reports five-hour and weekly percentages and resets for the general pool. Unlimited windows have no calculated remaining percentage. Verify the group before connecting. Separate keys can share a plan.
- **Hugging Face** — Supply a token with billing read permission. For personal credits enter your username. QuotaBar checks the authenticated name before reading the balance. For shared credits enable **Organization billing** and enter the organization name. The stored ID uses the prefix `org/`. The [Hub SDK get_credits implementation](https://github.com/huggingface/huggingface_hub/blob/main/src/huggingface_hub/hf_api.py) covers multiple services. The USD balance cannot isolate inference spending.
- **Azure OpenAI** — Use an existing Azure CLI login with Monitoring Reader access. Paste the full resource ID from Properties, including the subscription, resource group and Cognitive Services account. QuotaBar runs [az monitor metrics list](https://learn.microsoft.com/en-us/cli/azure/monitor/metrics#az-monitor-metrics-list) with the selected subscription. It sums available hourly [Azure Monitor metrics](https://learn.microsoft.com/en-us/azure/ai-foundry/openai/monitor-openai-reference) for prompt tokens, generated tokens and requests since UTC midnight across deployments. Reporting may lag. Missing samples are omitted. Check Azure Monitor query charges before scheduling frequent reads.
- **OpenRouter** — Enable the API option and paste a standard inference key for the desired profile. GET /api/v1/key reads spend and, when supplied, the per-key limit and remaining allowance. This is not organization credit. All-time spend is never subtracted from a periodic cap. Two keys can share an upstream budget.
- **DeepSeek** — Supply an API key to read /user/balance. The dashboard separates balances by returned currency. Multiple keys may show one shared balance.
- **Kimi** — Use an international Moonshot API key for api.moonshot.ai. The available USD balance from /v1/users/me/balance is distinct from a consumer subscription.
- **Ollama Local** — Start the server. Turn on model monitoring. Blank uses http://127.0.0.1:11434. Enter a loopback HTTP or trusted HTTPS origin for another server. No credentials are sent. Installed and running model lists come from /api/tags and /api/ps. The Models tab includes reported sizes. For per-request metrics, save a completed non-streaming /api/generate JSON response locally, choose the card menu in the dashboard, Import report, and review before importing. The source file may contain sensitive text. QuotaBar only decodes model, timestamp, completion flag, counts and durations. Analytics shows the resulting series. No traffic interception.
- **Codex manual alternative** — Use a manual card and an authorized rate-limit export. With a trusted Codex CLI already logged in to the intended profile, run `Scripts/codex-report.py "$HOME/.codex" "$HOME/Desktop/quota.json"` with a new output filename. Verify the CLI login yourself first. The script starts the CLI app server in a temporary working directory and calls account/rateLimits/read. It does not read credential files. In the dashboard card menu select Import report. Choose the JSON result object, confirm the account and preview. The file modification time is the observation time. Prefer the per-limit map over its duplicate summary. Repeat with separate CLI homes if the CLI supports independent sessions. This export method does not poll. Direct Codex monitoring is available separately.
- **All entries without automatic support** — Select the product, create a manual account, use Open provider where available, verify the correct browser account and enter each known window separately. Link shared plans only once. The matrix links official references. For Custom use a descriptive name and group. No OAuth client, scopes, or API keys are needed for manual profiles.

## Extending

Add a product to Domain.swift and mark automatic capability only for a documented integration. Create a folder under Providers. Implement AIProvider.fetch with a Sendable response type and injected Transport. Restrict the endpoint, specify credential policy, label API readings with an API suffix and give each window a distinct series. Register it in ProviderRegistry. Check account editor labels and Keychain eligibility. Supply fixture tests covering missing fields, denied access, independent UUIDs and duplicated quota pools. Regenerate the project using XcodeGen. Never send a provider key to a configurable origin.

Version 0.3 adds a direct shared allowance and organization report picker for ChatGPT, Claude and Gemini. See [automatic source setup](AUTOMATIC_TRACKING.md) for Desktop OAuth, Claude Enterprise keys, exact scopes, refresh behavior and status command controls. Keep sourceMode empty for existing links. Choose only one source per profile.

For 0.6 start in Providers and use the search field or CLI login rows. New login creates a separate configuration context using an empty user-selected folder. Existing profile folders can be selected together. Discovery also checks the default loopback Ollama inventory. The [automatic tracking guide](AUTOMATIC_TRACKING.md) covers setup and source limitations.

## Organization API spend in 0.7

1. Choose **Providers → OpenAI API** or **Anthropic API**. Add one profile per billing organization. Use an authorized organization administrator credential with the minimum available reporting permissions. Avoid using a personal subscription login or a normal inference key.
2. Enter a unique organization ID and display name. The ID is a local duplicate check. Access scope is determined by the credential. Verify the organization in its console before connecting. Use a new profile if the billing organization changes.
3. Save to request current-month USD costs. Automatic refresh has a one-hour minimum. The provider may post costs later. A missing or incomplete report leaves the previous observation intact. Do not configure multiple keys for the same organization or sum overlapping billing sources.
4. Open **Spending** to review monthly totals. Pick the monthly spend series and one account under **Usage Analytics** for forecasts once enough data has accumulated.

The adapters use [OpenAI Costs](https://developers.openai.com/api/reference/resources/admin/subresources/organization/subresources/usage/methods/costs) and [Anthropic Cost Report](https://platform.claude.com/docs/en/api/admin/cost_report/retrieve). Neither supplies personal ChatGPT or Claude subscription quotas.

## Together AI

Choose Together AI, enable automatic monitoring, enter the organization ID and use an organization-scoped key with [billing usage access](https://docs.together.ai/reference/org-billing-usage). A project-only key cannot read this report. QuotaBar requests the current UTC month by completed hour and sums USD line item costs, including fixed charges. The report can lag. It checks the organization ID on every page. Empty or inconsistent reports do not overwrite the last reading. The scheduled minimum is one hour.

## Vercel AI Gateway

Choose Vercel AI Gateway and supply a Gateway API key. Enter a team ID or slug when needed. QuotaBar passes it as a query parameter following the [official Gateway SDK](https://github.com/vercel/ai/blob/main/packages/gateway/src/gateway-fetch-metadata.ts). The two observations are current balance and total consumed credits. Total consumption is excluded from monthly spend. Avoid tracking the same team with multiple keys. The scheduled minimum is five minutes.

## GitHub Copilot personal AI credits

Under **Providers → GitHub Copilot**, enable automatic monitoring. Enter the GitHub username without @ and a fine-grained token with **Plan** read permission for that personal account. The [GitHub billing usage API](https://docs.github.com/en/rest/billing/usage?apiVersion=2026-03-10) reports directly billed user usage. The card sums gross Copilot AI credits across models for the requested UTC calendar month. It excludes organizational seats, money, discounts and remaining entitlement. QuotaBar requires a matching username, year and month. An empty report or unknown credit unit produces a status message.

## Cursor member spending

Under **Providers → Cursor**, enable automatic monitoring and enter a team key authorized for [the Admin API spending report](https://cursor.com/docs/account/teams/admin-api) and the member's exact email. The app requests the current billing cycle, searches by email and accepts only a single exact match on a single results page. The USD observation converts on-demand spend from cents, retaining fractional cents. The team report may cover several products. Included usage and other team members are excluded. The amount is displayed separately from calendar-month API totals.

One Cursor team key can monitor multiple distinct email profiles. Use one monitored team per member email. Confirm the team before rotating a key. The email match alone cannot prove which team issued the key. Both integrations use a scheduled minimum of 15 minutes and have been tested with simulated reports only.

## Grok / xAI

Enable automatic monitoring and enter a team UUID and [Management API key](https://docs.grok.com/developers/management-api-guide.md) authorized to read billing. QuotaBar uses the [team prepaid balance](https://docs.grok.com/developers/rest-api-reference/management/billing.md). Purchased credits appear as negative ledger amounts. The card negates the total and divides by 100 to display available USD. The result does not describe Grok app subscription limits or postpaid charges. A mismatched team in the change list rejects the response.

## Mistral AI

Use an organization admin key that can read the [spend-limit endpoint](https://docs.mistral.ai/api/endpoint/beta/admin/billing). The monthly completion flag displays **Reached** or **Not reached**. The stored binary observation uses 1 and 0 respectively. It does not represent percent used, a balance or a dollar amount. Check the key’s organization before saving. Both admin integrations use a 15-minute minimum scheduled interval.

## OpenAI compatible

Enable automatic monitoring and enter a trusted loopback server origin including the port, for example http://127.0.0.1:8080. Omit /v1. The app reads /metrics without a credential. [llama.cpp](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md) needs --metrics in single-model mode. [vLLM](https://docs.vllm.ai/en/latest/design/metrics/) publishes prompt and generation token counters. The app adds counter values from distinct label sets per server family and discards the labels. Counters cover the serving process and can reset on restart. Only configure one profile per port. Generic remote OpenAI-compatible chat endpoints remain manual.

A local llama.cpp server was verified with a real completion request. vLLM, Mistral and xAI were tested with fixtures only.

## OpenCode

Install a trusted version that supports [JSON statistics](https://opencode.ai/docs/cli/commands/). Choose **Providers → CLI logins → Check logins**. QuotaBar searches its standard CLI paths and ~/.opencode/bin. Select **Set up OpenCode** or add the product through the catalog and enable automatic monitoring. Saving starts checks with `opencode stats --json --days 1 --standalone`.

The single local source covers the CLI database across projects and logins. The app keeps the current local day's sessions, prompts, input, output, reasoning, cache reads, cache writes and CLI-reported USD cost. The cost is an estimate and excluded from billed API totals. New calendar days start a new daily total. OpenCode outputs larger than the CLI transport limit of 2 MB cannot be imported.

## AWS Bedrock

Choose **Providers → AWS Bedrock**, enable automatic monitoring and enter a trusted AWS CLI v2 profile name, region, exact CloudWatch ModelId and 12-digit AWS account ID. Use a signed-in profile configured with permission for `cloudwatch:GetMetricStatistics`. The app first checks the account with [GetCallerIdentity](https://docs.aws.amazon.com/cli/latest/reference/sts/get-caller-identity.html). A mismatch stops the refresh.

Each refresh requests three [Bedrock metrics](https://docs.aws.amazon.com/bedrock/latest/userguide/monitoring-runtime-metrics.html) through [GetMetricStatistics](https://docs.aws.amazon.com/cli/latest/reference/cloudwatch/get-metric-statistics.html). It sums input tokens, output tokens and invocations separately for the selected model since midnight UTC. Missing samples are omitted. Reports may lag, and AWS requests may incur charges. Model usage is distinct from a quota or dollar balance. Add a separate profile for another region or model. Scheduled checks have a 15-minute minimum. Use only trusted AWS configurations, as the CLI may run a configured credential helper.
