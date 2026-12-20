# Provider evidence and boundaries
Documentation survey 2026-12-18 UTC. Class 1 is an official API, 3 a supported CLI, 4 authorized local tracking, 5 estimated OCR, and 6 manual entry. Automatic products also support manual use. This is a documentation check only. For every row unless specified, billing, OAuth grants, keys for reporting, CLI or log authorization, plan discovery, model quotas, reset timestamps and numerical rate limits are unverified. Manual accounts require no permissions and make no requests. All products support independent UUIDs. A repeated key or shared workspace may reflect the same balance. No automatic third party login switching.

|Product|Class|Scope and constraints|Official docs|
|---|---|---|---|
|OpenAI · ChatGPT|3 shared / 5|Plan and model caps vary|[Reference](https://help.openai.com/en/articles/11369540-using-codex-with-your-chatgpt-plan)|
|OpenAI · Codex|3|App server tied to active login, shared plan possible|[Reference](https://developers.openai.com/codex/app-server)|
|Google · Antigravity|3|Plan-dependent limits|[Reference](https://antigravity.google/docs/plans)|
|Google · Gemini|5 / 6|App limits by feature|[Reference](https://support.google.com/gemini/answer/16275805?hl=en)|
|Anthropic · Claude|4 shared / 5|Plan windows depend on workload|[Reference](https://support.claude.com/en/articles/11647753-how-do-usage-and-length-limits-work)|
|Anthropic · Claude Code|4|CLI context may share Claude limits|[Reference](https://code.claude.com/docs/en/how-claude-code-works?_rsc=1tg4o)|
|Ollama · Ollama Local|1|API tags and ps, no key on loopback, generation response required for token counts|[Reference](https://docs.ollama.com/api/tags)|
|Command Code · Command Code|6|MOAT API credits distinct from plan allowance|[Reference](https://commandcode.ai/docs/resources/pricing-limits)|
|Cursor · Cursor|1|Team Admin API key with spend access, member email, current cycle on-demand cents, no personal allowance|[Spend](https://cursor.com/docs/account/teams/admin-api)|
|GitHub · GitHub Copilot|1|Personal billing, username and Plan read permission, monthly gross AI credits, excludes managed seats|[Billing](https://docs.github.com/en/rest/billing/usage?apiVersion=2026-03-10)|
|Windsurf · Windsurf|6|Plan and admin reporting|[Reference](https://docs.windsurf.com/pt-BR/windsurf/accounts/usage)|
|OpenRouter · OpenRouter|1|API bearer key spend and per-key cap, reset period may vary|[Reference](https://openrouter.ai/docs/api/reference/limits)|
|OpenAI · OpenAI API|1|Current month organization costs with admin access|[Costs](https://developers.openai.com/api/reference/resources/admin/subresources/organization/subresources/usage/methods/costs)|
|Anthropic · Anthropic API|1|Current month organization costs with admin access|[Reference](https://platform.claude.com/docs/en/manage-claude/usage-cost-api)|
|Google · Google AI Studio|6|Project billing separate from Gemini|[Reference](https://ai.google.dev/gemini-api/docs/billing)|
|Perplexity · Perplexity|6|Developer and consumer products separate|[Reference](https://docs.perplexity.ai/)|
|xAI · Grok / xAI|1|Management API team prepaid credits in USD. Requires a billing-authorized management key and team UUID.|[Billing](https://docs.grok.com/developers/rest-api-reference/management/billing.md)|
|DeepSeek · DeepSeek|1|API bearer balance by currency|[Reference](https://api-docs.deepseek.com/api/get-user-balance/)|
|Mistral · Mistral AI|1|Admin API completion monthly limit reached flag, no numeric allowance.|[Admin billing](https://docs.mistral.ai/api/endpoint/beta/admin/billing)|
|Moonshot · Kimi|1|API bearer available balance USD|[Reference](https://platform.moonshot.ai/docs/api/balance)|
|Alibaba · Qwen|6|Model Studio telemetry by project|[Reference](https://www.alibabacloud.com/help/en/model-studio/model-telemetry)|
|Z.ai · Z.ai / GLM|6|Coding plan separate from inference|[Reference](https://docs.z.ai/devpack/faq)|
|Tavily · Tavily|1|Key and account credits, overlapping scopes|[Usage](https://docs.tavily.com/documentation/api-reference/endpoint/usage)|
|Firecrawl · Firecrawl|1|Team remaining credits and billing period|[Team credits](https://docs.firecrawl.dev/api-reference/endpoint/credit-usage)|
|ElevenLabs · ElevenLabs|1|Subscription characters, tier and reset|[Subscription](https://elevenlabs.io/docs/api-reference/user/subscription/get)|
|MiniMax · MiniMax|1|International plan general pool, five-hour and weekly limits|[Reference](https://platform.minimax.io/docs/m-plan/usage-rules#api-query)|
|Cline · Cline|6|Task cost depends on backend|[Reference](https://docs.cline.bot/core-workflows/task-management)|
|Roo Code · Roo Code|6|Backend dependent, service availability uncertain|[Reference](https://docs.roocode.com/)|
|OpenCode · OpenCode|3|The standalone CLI reports local-day prompts, tokens, sessions and cost across all projects in the default database. One combined source.|[CLI stats](https://opencode.ai/docs/cli/commands/)|
|AWS · Amazon Q Developer|6|Admin activity dashboard|[Reference](https://docs.aws.amazon.com/amazonq/latest/qdeveloper-ug/dashboard.html)|
|AWS · Kiro|6|Plan credits|[Reference](https://kiro.dev/faq/)|
|JetBrains · JetBrains AI|6|Plan credits|[Reference](https://www.jetbrains.com/store/ai/?billing=monthly)|
|Vercel · Vercel AI Gateway|1|Current balance and total consumed credits|[Gateway SDK](https://github.com/vercel/ai/blob/main/packages/gateway/src/gateway-fetch-metadata.ts)|
|Together · Together AI|1|UTC month organization cost through completed hours|[Billing API](https://docs.together.ai/reference/org-billing-usage)|
|Groq · Groq|6|Monthly billing|[Reference](https://console.groq.com/docs/billing-faqs)|
|Hugging Face · Hugging Face|1|Personal or organization Hub credit balance|[Hub SDK](https://github.com/huggingface/huggingface_hub/blob/main/src/huggingface_hub/hf_api.py)|
|Microsoft · Azure OpenAI|3|Azure CLI, UTC-day Azure Monitor resource metrics|[Reference](https://learn.microsoft.com/en-us/azure/ai-foundry/openai/monitor-openai-reference)|
|AWS · AWS Bedrock|1 via 3|Named AWS CLI profile, account check, region and ModelId. CloudWatch hourly sums since UTC midnight. Requires read access.|[Metrics](https://docs.aws.amazon.com/bedrock/latest/userguide/monitoring-runtime-metrics.html)|
|Google · Google Vertex AI|6|Cloud monitoring project access|[Reference](https://cloud.google.com/blog/products/ai-machine-learning/get-to-know-vertex-ai-model-monitoring)|
|Ollama · Ollama Cloud|6|Cloud API key does not establish quota access|[Reference](https://docs.ollama.com/cloud)|
|Custom · OpenAI compatible|1 local|Local server input and output token counters, loopback only. Requires an enabled metrics endpoint.|[llama.cpp](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md) and [vLLM](https://docs.vllm.ai/en/latest/design/metrics/)|
|Custom · Custom|6|User supplied measurements|User-defined|

[Ollama running models](https://docs.ollama.com/api/ps) and [generation](https://docs.ollama.com/api/generate) have different scopes. Reviewed [CodexBar](https://github.com/steipete/CodexBar) for provider presentation. No code, session extraction or private APIs adopted.

## Automatic paths

|Product|Read operation|Authorization|Accuracy and scope|Account and polling constraints|
|---|---|---|---|---|
|OpenRouter|GET /api/v1/key|Standard bearer|Provider-reported key-level daily, weekly, monthly and lifetime spend. Uses explicit limit_remaining only for cap capacity|Independent keys may share a budget. No reset instant inferred|
|DeepSeek|GET /user/balance|API bearer|Reported total per currency|Repeated account balances must not be summed|
|Kimi international|GET /v1/users/me/balance|API bearer|Reported available USD balance|No plan, model or window claims|
|Ollama Local|GET /api/tags and /api/ps|Explicit trusted origin, no key|Server inventory point in time. Optional final generation report has per-response statistics|Separate servers. No global usage claim|
|Codex|CLI app server account/rateLimits/read|User-authorized CLI home|Supplied windows, percentages and reset times only. File time indicates report freshness|Export per session. CLI version dependent, no scheduler|

No verified universal numeric reporting allowance. Use manual refresh or conservative polling. The scheduler honors explicit Retry-After values while running. Product documentation and dashboard links may change. Command Code refers to commandcode.ai and its MOAT platform. The evidence survey distinguishes app support from third-party API availability.

## 0.2 research addendum · 2026-12-18 UTC

These entries supersede the earlier manual-only classification where explicitly enabled.

|Product|Source|Scope, permission and isolation|
|---|---|---|
|Codex|3 · [App Server](https://developers.openai.com/codex/app-server) and installed codex-cli 0.133.0 generated schema|Use account/read and account/rateLimits/read, including optional plan and a single reported credits balance, in a selected CODEX_HOME. Require an existing ChatGPT login and expected email, with separate CLI homes for simultaneous profiles. No API-key billing inference.|
|ChatGPT|3 · [shared usage](https://help.openai.com/en/articles/20001625-understanding-chatgpt-and-codex-shared-usage-limits)|Only link a user-confirmed shared allowance to Codex. Rollout, seat and plan vary. No independent personal messages, storage or image counters.|
|Claude Code|4 · [status line](https://code.claude.com/docs/en/statusline)|Opt-in command receives rate_limits windows and current context counts. Windows may be absent until activity. Each CLI configuration must use its own destination.|
|Claude|4 · [subscription limits](https://support.claude.com/en/articles/11647753-how-do-usage-and-length-limits-work)|Link an explicitly matched Claude Code account for shared five-hour and seven-day usage. Exclude session tokens and gateway spend.|
|Gemini CLI|4 · [AfterModel hook](https://geminicli.com/docs/hooks/reference/)|Only model response usageMetadata when supplied. Streaming chunks can repeat counts. Never sum them.|
|Gemini Apps|6 · [consumer limits](https://support.google.com/gemini/answer/16275805)|No verified consumer polling interface. Gemini CLI observations cannot establish Gemini App remaining capacity.|
|Antigravity|3 · [agy usage](https://antigravity.google/docs/cli/commands/usage/)|CLI 1.5.22+ with eligible login. One active CLI session. Group buckets, fractions and optional reset dates. No Gemini API-key quota. No provider polling frequency established.|

No app-managed OAuth or consumer billing read access established by these sources. Keep hook and CLI setup opt-in. No scraping or automatic editing of external configuration.

Class 5 supplement for Gemini Apps, ChatGPT and Claude: user-authorized, local OCR of the newest image in a dedicated folder. [Gemini usage settings](https://support.google.com/gemini/answer/16275805) are viewed by the user. No browser access. Only explicitly labeled five-hour/session or weekly percentages in English qualify. Recognition can be wrong. Requires a fresh user-supplied image and cannot poll the web service.

## 0.3 automatic reporting research · 2026-12-18 UTC

|Profile|Class and evidence|Scope and authorization|
|---|---|---|
|ChatGPT shared|3 · [OpenAI shared usage](https://help.openai.com/en/articles/20001625-understanding-chatgpt-and-codex-shared-usage-limits), [Codex app server](https://developers.openai.com/codex/app-server)|Only a confirmed shared plan. Direct profile checks the installed Codex login and takes only the Codex percentage buckets. No verified separate consumer message counter. [Workspace keys](https://help.openai.com/en/articles/20001407-managing-admin-keys-in-admin-console) do not establish a public personal quota endpoint.|
|Claude shared|4 · [Claude Code status line](https://code.claude.com/docs/en/statusline), [usage policy](https://support.claude.com/en/articles/11647753-how-do-usage-and-length-limits-work)|On activity in the matching configured CLI session, accept subscription windows only. No passive polling of Claude web sessions.|
|Claude Enterprise|1 · [member activity](https://platform.claude.com/docs/en/api/http/organization/analytics/users/list), [key provisioning](https://platform.claude.com/docs/en/manage-claude/analytics-api)|Enterprise read:analytics key and tagged user ID. Daily chat messages, delayed UTC reporting. No personal limits or spend calculated.|
|Gemini Workspace|1 and 2 · [event schema](https://developers.google.com/workspace/admin/reports/v1/appendix/activity/gemini-in-workspace-apps), [Activities.list](https://developers.google.com/workspace/admin/reports/reference/rest/v1/activities/list), [desktop OAuth](https://developers.google.com/identity/protocols/oauth2/native-app)|Reports API enabled, authorized Workspace administrator, audit read-only scope. Count reported feature_utilization events for gemini_app by member. No personal tokens or quota inference.|
|Gemini personal|No verified live API · [Usage Limits](https://support.google.com/gemini/answer/16275805)|Only manual or optional local screenshot fallback. Workspace, Antigravity and Gemini CLI do not measure this personal allowance.|

## 0.4 login discovery · 2026-12-18 UTC

- [Codex app server](https://developers.openai.com/codex/app-server) account/read with refreshToken false returns the current ChatGPT login for the chosen CODEX_HOME. Never inspect auth.json. The installed client supports a single login per CLI home.
- [Claude CLI](https://code.claude.com/docs/en/cli-reference) auth status --json reports login and auth method. A [separate profile](https://code.claude.com/docs/en/settings) uses CLAUDE_CONFIG_DIR. Only claude.ai status sources are candidates for subscription monitoring.
- [Antigravity authentication](https://antigravity.google/docs/install/) supports agy login --status. agy usage --json returns group buckets. The status command exposes one active login. If there is a recognizable email, bind and recheck it. The status text is version dependent.
- [Gemini CLI configuration](https://geminicli.com/docs/reference/configuration/) supports GEMINI_CLI_HOME with settings in its .gemini subdirectory. No verified noninteractive identity probe. Use explicitly associated [AfterModel hooks](https://geminicli.com/docs/hooks/reference/) for observations only. A discovered command or folder does not establish a valid login.

## 0.5 installation and sign-in

- [Claude Code setup](https://code.claude.com/docs/en/setup), [Codex](https://formulae.brew.sh/cask/codex) and [Antigravity](https://formulae.brew.sh/cask/antigravity-cli) use Homebrew casks. QuotaBar runs claude auth login --claudeai, codex login or agy login with the selected environment.
- [Gemini CLI installation](https://geminicli.com/docs/get-started/installation/) uses the published npm package. [Homebrew](https://formulae.brew.sh/formula/gemini-cli) marked its formula deprecated. [Authentication](https://geminicli.com/docs/get-started/authentication/) depends on eligibility. [Google's consumer deprecation](https://developers.google.com/gemini-code-assist/docs/deprecations/code-assist-individuals) supersedes general instructions for individual, AI Pro and AI Ultra subscriptions. Antigravity quotas do not represent Gemini Apps limits.

## 0.7 organization cost readers

[OpenAI Costs](https://developers.openai.com/api/reference/resources/admin/subresources/organization/subresources/usage/methods/costs) uses GET /v1/organization/costs with a Unix timestamp and admin bearer token. [Anthropic reporting](https://platform.claude.com/docs/en/build-with-claude/usage-cost-api) uses GET /v1/organizations/cost_report with an RFC 3339 start, the x-api-key header and anthropic-version 2026-10-21. Decimal USD cents are converted to dollars only for Anthropic. Both readers start at the current UTC month boundary, follow page tokens and reject unsupported currencies, repeated buckets, missing results and incomplete pagination. The total is stored as a cumulative monthly snapshot. Both integrations have fixture coverage. Real tenant permissions and response behavior are unverified.
