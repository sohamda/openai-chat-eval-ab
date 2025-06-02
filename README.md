# AI Evaluation and Online Experimentation for Chat Application using Azure OpenAI (Python)

[![Open in GitHub Codespaces](https://github.com/codespaces/badge.svg)](https://codespaces.new/azure-samples/openai-chat-app-eval-ab)

## Project Setup

The project includes all the infrastructure and configuration needed to provision Azure OpenAI resources and deploy the app to [Azure Container Apps](https://learn.microsoft.com/azure/container-apps/overview) using the [Azure Developer CLI](https://learn.microsoft.com/azure/developer/azure-developer-cli/overview). Feature management is via [Azure App Configuration](https://learn.microsoft.com/en-us/azure/azure-app-configuration/concept-feature-management) with application logs and OpenAI logs in [Azure Monitor](https://learn.microsoft.com/en-us/azure/azure-monitor/overview), and A/B testing analysis with [Online Experimentation](https://aka.ms/exp/public/docs) (in private preview). AI Evaluation is performed using the [Azure AI Evaluation SDK](https://learn.microsoft.com/en-us/python/api/overview/azure/ai-evaluation-readme?view=azure-python-preview). By default, the app will use managed identity to authenticate.

We recommend first going through the [deploying steps](#deploying) before running this app locally,
since the local app needs credentials for Azure OpenAI to work properly.

* [Features](#features)
* [Architecture diagram](#architecture-diagram)
* [Getting started](#getting-started)
  * [GitHub Codespaces](#github-codespaces)
  * [Local Environment](#local-environment)
* [Deploying](#deploying)
* [Development server](#development-server)
* [Prompt Testing](#prompt-testing)
* [Guidance](#guidance)
  * [Costs](#costs)
  * [Security Guidelines](#security-guidelines)
* [Resources](#resources)

## Features

![Screenshot of the chat app](docs/screenshot_chatapp.png)

* A Python [Quart](https://quart.palletsprojects.com/en/latest/) app that uses the [openai](https://pypi.org/project/openai/) package to generate responses to user messages.
* A basic HTML/JS frontend that streams responses from the backend using [JSON Lines](http://jsonlines.org/) over a [ReadableStream](https://developer.mozilla.org/en-US/docs/Web/API/ReadableStream).
* [Bicep files](https://docs.microsoft.com/azure/azure-resource-manager/bicep/) for provisioning Azure resources, including Azure OpenAI, Azure Container Apps, Azure Container Registry, Azure Log Analytics, Application Insights, App Configuration with experiment workspace, Storage account, and RBAC roles.
* [Online Experimentation](https://aka.ms/exp/public/docs) to quickly iterate system prompt changes using a re-usable [Feature Flag](https://learn.microsoft.com/en-us/azure/azure-app-configuration/concept-feature-management)
* Safe rollout of prompt changes with pre-production [AI Evaluation](https://learn.microsoft.com/en-us/python/api/overview/azure/ai-evaluation-readme?view=azure-python-preview) (e.g. fluency, safety, etc)
* Gen AI metrics (e.g. token count) with telemetry collected via [traceloop](https://www.traceloop.com/docs/openllmetry/integrations/azure) and custom metrics (e.g. user thumb up/down) to analyze experiment impact
* Fully automated CI/CD workflows offering a streamlined experience for [Online Experimentation](https://aka.ms/exp/public/docs), including metric authoring and experiment analysis results posted back to a branch of the git repo
* Advanced visualization with [Azure Workbook](https://learn.microsoft.com/en-us/azure/azure-monitor/visualize/workbooks-overview) and interactive analysis with [Azure Monitor Logs](https://learn.microsoft.com/en-us/azure/azure-monitor/logs/data-platform-logs)


## Architecture diagram

![Architecture diagram: Azure Container Apps inside Container Apps Environment, connected to Container Registry with Container, connected to Managed Identity for Azure OpenAI](docs/readme_diagram.png)

## Getting started

> [!IMPORTANT]
> Since A/B experimentation feature is currently in private preview, please sign up [here](https://aka.ms/genAI-CI-CD-private-preview) to get access for your Azure Subscription before you get started. For support if you already have private preview access please reach out to exp-preview-fb@microsoft.com.

You have a few options for getting started with this template.
The quickest way to get started is GitHub Codespaces, since it will setup all the tools for you, but you can also [set it up locally](#local-environment).

We recommend first going through the [deploying steps](#deploying) before running this app locally,
since the local app needs credentials for Azure OpenAI to work properly.


### GitHub Codespaces

The easiest option is to run this template virtually by using GitHub Codespaces.

1. [Create a new repository from this template](https://docs.github.com/en/repositories/creating-and-managing-repositories/creating-a-repository-from-a-template) using the `Use this template` button.

   ![Use template in codespace](docs/use-template-new-repo.png)

2. [Create a codespace for the repository](https://docs.github.com/en/codespaces/developing-in-a-codespace/creating-a-codespace-for-a-repository) under the `Code` dropdown.

   ![Open codespace](docs/open-codespace.png)

3. Open a terminal window in the codespace.

4. Continue with the [deploying steps](#deploying)


### Local Environment

If you're not using one of the above options for opening the project, then you'll need to:

1. [Create a new repository from this template](https://docs.github.com/en/repositories/creating-and-managing-repositories/creating-a-repository-from-a-template) using the `Use this template` button.

2. Make sure the following tools are installed:

    * [Azure Developer CLI (azd)](https://aka.ms/install-azd)
    * [Python 3.10+](https://www.python.org/downloads/)
    * [Docker Desktop](https://www.docker.com/products/docker-desktop/)
    * [Git](https://git-scm.com/downloads)

3. Download the project code:

    ```shell
    azd init -t openai-chat-app-eval-ab
    ```

4. Open the project folder
5. Create a [Python virtual environment](https://docs.python.org/3/tutorial/venv.html#creating-virtual-environments) and activate it.
6. Install required Python packages:

    ```shell
    pip install -r requirements-dev.txt
    ```

7. Install the app as an editable package:

    ```shell
    python3 -m pip install -e src
    ```

8. Continue with the [deploying steps](#deploying).

## Deploying

Once you've opened the project in [Codespaces](#github-codespaces) or [locally](#local-environment), you can deploy it to Azure.

### Azure account setup

1. Sign up for a [free Azure account](https://azure.microsoft.com/free/) and create an Azure Subscription.
2. Request access to Azure OpenAI Service by completing the form at [https://aka.ms/oai/access](https://aka.ms/oai/access) and awaiting approval.
3. Check that you have the necessary permissions:

    * Your Azure account must have `Microsoft.Authorization/roleAssignments/write` permissions, such as [Role Based Access Control Administrator](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles#role-based-access-control-administrator-preview), [User Access Administrator](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles#user-access-administrator), or [Owner](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles#owner). If you don't have subscription-level permissions, you must be granted [RBAC](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles#role-based-access-control-administrator-preview) for an existing resource group and [deploy to that existing group](/docs/deploy_existing.md#resource-group).
    * Your Azure account also needs `Microsoft.Resources/deployments/write` permissions on the subscription level.

### Deploying with azd

1. Login to Azure:

    ```shell
    azd auth login
    ```

2. Provision and deploy all the resources:

    ```shell
    azd up
    ```

    It will prompt you to provide an `azd` environment name (like "chat-app"), select a subscription from your Azure account, and select a [location where OpenAI is available](https://azure.microsoft.com/explore/global-infrastructure/products-by-region/?products=cognitive-services&regions=all) (like "swedencentral"). Then it will provision the resources in your account and deploy the latest code. If you get an error or timeout with deployment, changing the location can help, as there may be availability constraints for the OpenAI resource.

3. When `azd` has finished deploying, you'll see an endpoint URI in the command output. Visit that URI, and you should see the chat app! 🎉
4. When you've made any changes to the app code, you can just run:

    ```shell
    azd deploy
    ```

### Continuous deployment with GitHub Actions

This project includes a [GitHub Actions workflow](.github/workflows/azure-dev.yml) to deploy the resources to Azure
on every push to the main branch. That workflow requires several Azure-related authentication secrets
to be stored as GitHub Actions secrets. To set that up, run:

```shell
azd pipeline config
```

> [!NOTE]
> If you are using the web-based codespace and `azd pipeline config` runs into an auth error like "ERROR: failed to create or update service principal", you can follow [this solution](https://learn.microsoft.com/en-us/azure/developer/azure-developer-cli/troubleshoot?tabs=Browser#azd-pipeline-config-failure-due-to-conditional-access-policy) to resolve the issue. Alternatively, you can open the codespace in VS Code Desktop and run the command from there.

> [!IMPORTANT]
> After the `azd pipeline config` command, the initial run of the [GitHub Actions workflow](.github/workflows/azure-dev.yml) might fail with error message: "Customer lack access to source tables - AppDependencies".
> This failure is caused by the latency required for RBAC permissions to propagate (see [Bicep issue](https://github.com/Azure/bicep/issues/1013)).
> Please re-run the workflow (see [GitHub Actions documentation](https://docs.github.com/en/actions/managing-workflow-runs-and-deployments/managing-workflow-runs/re-running-workflows-and-jobs)) to resolve this issue and successfully deploy the app.


## Development server

Assuming you've run the steps to [open the project](#getting-started) and the steps in [Deploying](#deploying), you can now run the Quart app in your development environment:

1. Copy `.env.sample` into `.env`:

    ```shell
    cp .env.sample .env
    ```

2. Run this command to get the value of `AZURE_OPENAI_ENDPOINT` from your deployed resource group and paste it in the `.env` file:

    ```shell
    azd env get-value AZURE_OPENAI_ENDPOINT
    ```

3. Run this command to get the value of `AZURE_TENANT_ID` from your deployed resource group and paste it in the `.env` file:

    ```shell
    azd env get-value AZURE_TENANT_ID
    ```

4. Run this command to get the value of `APPLICATIONINSIGHTS_CONNECTION_STRING` from your deployed resource group and paste it in the `.env` file:

    ```shell
    azd env get-value APPLICATIONINSIGHTS_CONNECTION_STRING
    ```

5. Run this command to get the value of `APP_CONFIGURATION_ENDPOINT` from your deployed resource group and paste it in the `.env` file:

    ```shell
    azd env get-value APP_CONFIGURATION_ENDPOINT
    ```

6. Run the development server:

    ```shell
    python -m quart --app src.quartapp run --port 50505 --reload
    ```

This will start the app on port 50505, and you can access it at `http://localhost:50505`.

## Prompt testing

To test out prompt changes using AI Evaluation and A/B experiment:
* Make an edit, for example,
   - Update [feature flag](src/quartapp/data/feature-flags.json) to use a different system prompt variant (e.g. changing `adventurous` to `tactful`)
   - Update a metric (e.g. changing the description) in a [metric config](.config/metrics-feedback.json) file
   - Add a new system prompt style, or update an existing system prompt message in the [system prompts variants](./src/quartapp/data/prompts.json) file
* Submit a PR and observe the job summary from the pre-merge [AI Evaluator validation](github/workflows/test-ai-evaluation.yaml) GitHub Actions workflow run.
  ![Screenshot of the chat app](docs/ai-eval-results.png)
* Merge the PR and observe runs from the [automated workflow](.github/workflows/) including pre-production AI evaluation and deployment of feature flags and metrics.
* Interact with the sample chat app to observe prompt variant assigned for chat response. Reloading the chat page will trigger a new feature evaluation (i.e., variant assignment). Feature flags used in the app are configured to refresh every 30 secs. If needed, you can also click on the `Refresh Variants` button on the page or restart the Container App to trigger reloading feature flags from the App Configuration store.
* Invoke the [Simulate Experiment Traffic](.github/workflows/experiment-simulate-traffic.yaml) action to generate synthetic experiment traffic. You can also uncomment the `schedule` section in the workflow file to trigger the traffic simulation runs periodically.
* The experiment analysis results from the sample app interaction/traffic simulation will arrive within 2 hours and can be viewed from the job summary of the [Analyze Experiment](.github/workflows/experiment-analyze.yaml) workflow that runs daily. Results are also stored in the `analysis-results` branch (see [GitHub documentation](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-branches-in-your-repository/viewing-branches-in-your-repository)).
  ![Screenshot of the chat app](docs/experiment-results.png)

## Guidance

### Costs

Pricing varies per region and usage, so it isn't possible to predict exact costs for your usage.
The majority of the Azure resources used in this infrastructure are on usage-based pricing tiers.
However, Azure Container Registry has a fixed cost per registry per day.

You can try the [Azure pricing calculator](https://azure.com/e/2176802ea14941e4959eae8ad335aeb5) for the resources:

* Azure OpenAI Service: S0 tier, ChatGPT model. Pricing is based on token count. [Pricing](https://azure.microsoft.com/pricing/details/cognitive-services/openai-service/)
* Azure Container App: Consumption tier with 0.5 CPU, 1GiB memory/storage. Pricing is based on resource allocation, and each month allows for a certain amount of free usage. [Pricing](https://azure.microsoft.com/pricing/details/container-apps/)
* Azure Container Registry: Basic tier. [Pricing](https://azure.microsoft.com/pricing/details/container-registry/)
* Log Analytics/App Insights/Data export/Summary rule: Pay-as-you-go tier. Costs based on data ingested/exported. [Pricing](https://azure.microsoft.com/pricing/details/monitor/)
* Storage: Pay-as-you-go tier. Costs based on data size. [Pricing](https://azure.microsoft.com/en-us/pricing/details/storage/blobs/)
* Azure App Configuration: Standard. Base price per day. Additional charge based on request count [Pricing](https://azure.microsoft.com/en-us/pricing/details/app-configuration)

> [!WARNING]
> To avoid unnecessary costs, remember to take down your app if it's no longer in use,
> either by deleting the resource group in the Portal or running `azd down --force --purge`.

### Security Guidelines

This template uses [Managed Identity](https://learn.microsoft.com/entra/identity/managed-identities-azure-resources/overview) for authenticating to the Azure services.

Additionally, we have added [GitHub Action](https://github.com/microsoft/security-devops-action) that scans the infrastructure-as-code files and generates a report containing any detected issues. To ensure continued best practices in your own repository, we recommend that anyone creating solutions based on our templates ensure that the [GitHub secret scanning](https://docs.github.com/code-security/secret-scanning/about-secret-scanning) setting is enabled.

You may want to consider additional security measures, such as:

* Protecting the Azure Container Apps instance with a [firewall](https://learn.microsoft.com/azure/container-apps/waf-app-gateway) and/or [Virtual Network](https://learn.microsoft.com/azure/container-apps/networking?tabs=workload-profiles-env%2Cazure-cli).

## Resources

* [OpenAI Chat Application with Microsoft Entra Authentication - MSAL SDK](https://github.com/Azure-Samples/openai-chat-app-entra-auth-local): Similar to this project, but adds user authentication with Microsoft Entra using the Microsoft Graph SDK and MSAL SDK.
* [OpenAI Chat Application with Microsoft Entra Authentication - Built-in Auth](https://github.com/Azure-Samples/openai-chat-app-entra-auth-builtin): Similar to this project, but adds user authentication with Microsoft Entra using the Microsoft Graph SDK and built-in authentication feature of Azure Container Apps.
* [RAG chat with Azure AI Search + Python](https://github.com/Azure-Samples/azure-search-openai-demo/): A more advanced chat app that uses Azure AI Search to ground responses in domain knowledge. Includes user authentication with Microsoft Entra as well as data access controls.
* [Develop Python apps that use Azure AI services](https://learn.microsoft.com/azure/developer/python/azure-ai-for-python-developers)
