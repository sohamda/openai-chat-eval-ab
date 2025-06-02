import json
import os
import uuid

from azure.appconfiguration.provider import load
from azure.identity import DefaultAzureCredential
from azure.identity.aio import (
    AzureDeveloperCliCredential,
    ChainedTokenCredential,
    ManagedIdentityCredential,
    get_bearer_token_provider,
)
from azure.monitor.opentelemetry import configure_azure_monitor
from azure.monitor.opentelemetry.exporter import AzureMonitorTraceExporter
from featuremanagement import FeatureManager
from featuremanagement.azuremonitor import publish_telemetry, track_event
from openai import AsyncAzureOpenAI
from quart import (
    Blueprint,
    Response,
    current_app,
    render_template,
    request,
    stream_with_context,
)
from traceloop.sdk import Traceloop

script_dir = os.path.dirname(os.path.abspath(__file__))
print(script_dir)
bp = Blueprint("chat", __name__, template_folder="templates", static_folder="static")


# load variants from feature flag file
def load_feature_flag_variants(feature_flags_file, feature_flag_id):
    current_dir = os.path.dirname(os.path.abspath(__file__))
    with open(os.path.join(current_dir, "data", feature_flags_file)) as file:
        feature_flags = json.load(file).get("feature_management", {}).get("feature_flags", [])
        variants = next((flag["variants"] for flag in feature_flags if flag["id"] == feature_flag_id), [])
        return {variant["name"]: variant["configuration_value"] for variant in variants}


# Initialize app configuration and feature manager
def try_initialize_app_config():
    if os.getenv("APP_CONFIGURATION_ENDPOINT"):
        # Initialize feature manager with App Configuration
        bp.app_config = load(
            endpoint=os.getenv("APP_CONFIGURATION_ENDPOINT"),
            credential=DefaultAzureCredential(),  # can we use azure_credential?
            feature_flag_enabled=True,
            feature_flag_refresh_enabled=True,
            refresh_interval=30,  # 30 seconds
        )
        bp.feature_manager = FeatureManager(bp.app_config, on_feature_evaluated=publish_telemetry)
        current_app.logger.info("Configured Azure App Configuration")
        return True
    return False


@bp.before_app_serving
async def configure_openai():

    # Use ManagedIdentityCredential with the client_id for user-assigned managed identities
    user_assigned_managed_identity_credential = ManagedIdentityCredential(client_id=os.getenv("AZURE_CLIENT_ID"))

    # Use AzureDeveloperCliCredential with the current tenant.
    azure_dev_cli_credential = AzureDeveloperCliCredential(tenant_id=os.getenv("AZURE_TENANT_ID"), process_timeout=60)

    # Create a ChainedTokenCredential with ManagedIdentityCredential and AzureDeveloperCliCredential
    #  - ManagedIdentityCredential is used for deployment on Azure Container Apps

    #  - AzureDeveloperCliCredential is used for local development
    # The order of the credentials is important, as the first valid token is used
    # For more information check out:

    # https://learn.microsoft.com/azure/developer/python/sdk/authentication/credential-chains?tabs=ctc#chainedtokencredential-overview
    azure_credential = ChainedTokenCredential(user_assigned_managed_identity_credential, azure_dev_cli_credential)
    current_app.logger.info("Using Azure OpenAI with credential")

    bp.app_config = None
    bp.feature_manager = None
    if os.getenv("APPLICATIONINSIGHTS_CONNECTION_STRING"):
        configure_azure_monitor()
        current_app.logger.info("Configured Azure Monitor")

        exporter = AzureMonitorTraceExporter()
        # disable batch should be false in production
        Traceloop.init(app_name=__name__, exporter=exporter, disable_batch=True)
        current_app.logger.info("Tracking OpenAI request using Traceloop")

        try_initialize_app_config()

    # Get the token provider for Azure OpenAI based on the selected Azure credential
    token_provider = get_bearer_token_provider(azure_credential, "https://cognitiveservices.azure.com/.default")
    if not os.getenv("AZURE_OPENAI_ENDPOINT"):
        raise ValueError("AZURE_OPENAI_ENDPOINT is required for Azure OpenAI")
    if not os.getenv("AZURE_OPENAI_CHAT_DEPLOYMENT"):
        raise ValueError("AZURE_OPENAI_CHAT_DEPLOYMENT is required for Azure OpenAI")

    # Load the prompt collection available for A/B testing
    bp.prompt_variants = load_feature_flag_variants("feature-flags.json", "system_prompt")

    # Create the Asynchronous Azure OpenAI client
    bp.openai_client = AsyncAzureOpenAI(
        api_version=os.getenv("AZURE_OPENAI_API_VERSION") or "2024-08-01-preview",
        azure_endpoint=os.getenv("AZURE_OPENAI_ENDPOINT"),
        azure_ad_token_provider=token_provider,
    )
    # Set the model name to the Azure OpenAI model deployment name
    bp.openai_model = os.getenv("AZURE_OPENAI_CHAT_DEPLOYMENT")


@bp.after_app_serving
async def shutdown_openai():
    await bp.openai_client.close()


@bp.get("/")
async def index():
    return await render_template("index.html")


@bp.post("/chat/stream")
async def chat_handler():
    if bp.app_config is not None:
        bp.app_config.refresh()

    request_json = await request.get_json()
    request_messages = request_json["messages"]

    prompt_variant_override = request_json.get("promptVariant")
    feature_flag_disabled = request_json.get("featureFlagDisabled", False)
    use_feature_flag = not feature_flag_disabled and bp.feature_manager is not None

    session_id = request_json.get("sessionState", {}).get("sessionId", str(uuid.uuid4()))
    chat_id = request_json.get("chatId", str(uuid.uuid4()))
    Traceloop.set_association_properties({"TargetingId": session_id, "ChatId": chat_id})

    # Apply prompt variant override, if provided, otherwise fetch feature flag for system prompt
    prompt_variant_name = prompt_variant_override
    system_prompt = "You are a helpful assistant."
    if prompt_variant_override:
        system_prompt = bp.prompt_variants.get(prompt_variant_override, system_prompt)
    elif use_feature_flag:
        prompt_variant = bp.feature_manager.get_variant("system_prompt", session_id)
        if prompt_variant:
            prompt_variant_name = prompt_variant.name
            system_prompt = prompt_variant.configuration or system_prompt

    @stream_with_context
    async def response_stream():
        # This sends all messages, so API request may exceed token limits
        all_messages = [
            {"role": "system", "content": system_prompt},
        ] + request_messages
        chat_coroutine = bp.openai_client.chat.completions.create(
            # Azure Open AI takes the deployment name as the model name
            model=bp.openai_model,
            messages=all_messages,
            stream=True,
        )
        try:
            if prompt_variant_name is not None:
                yield json.dumps({"variant": prompt_variant_name}) + "\n"
            async for event in await chat_coroutine:
                event_dict = event.model_dump()
                if event_dict["choices"]:
                    yield json.dumps(event_dict["choices"][0], ensure_ascii=False) + "\n"
        except Exception as e:
            current_app.logger.error(e)
            error = {"Error": str(e), "StatusCode": e.status_code, "Code": e.code}
            track_event("ErrorLLM", session_id, error)
            yield json.dumps({"error": str(e)}, ensure_ascii=False) + "\n"

    return Response(response_stream())


@bp.post("/feedback")
async def feedback_handler():
    try:
        feedback_data = await request.get_json()
        session_id = feedback_data.get("sessionId")
        score = feedback_data.get("score")
        if session_id is not None and score is not None:
            track_event("UserFeedback", session_id, {"Score": score})
            return json.dumps({"message": "Feedback received successfully"}), 200
        return json.dumps({"message": "Bad request. Missing argument."}), 400
    except Exception as e:
        current_app.logger.error(f"Error processing feedback: {e}")
        return json.dumps({"error": "Internal server error"}), 500


@bp.get("/prompt-variants")
async def prompt_variants():
    return json.dumps(bp.prompt_variants), 200


@bp.post("/refresh-variants")
async def refresh_variants():
    if bp.app_config is None:
        initialized = try_initialize_app_config()
        message = "App Config initialized" if initialized else "App Config not initialized"
        return json.dumps({"message": message}), 200
    else:
        bp.app_config.refresh()
        return json.dumps({"message": "Variants refreshed"}), 200
