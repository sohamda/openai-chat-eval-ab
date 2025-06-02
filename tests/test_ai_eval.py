import asyncio
import json
import os
import uuid

import httpx
import pytest
import pytest_asyncio

import quartapp


@pytest_asyncio.fixture
async def eval_client():
    quart_app = quartapp.create_app(testing=True)

    async with quart_app.test_app() as test_app:
        quart_app.config.update({"TESTING": True})
        yield test_app.test_client()


def get_eval_data_set():
    current_dir = os.path.dirname(__file__)
    file_path = os.path.join(current_dir, "evals/eval-data-set.json")
    with open(file_path) as file:
        dataSet = json.load(file)
    return dataSet


async def evaluate_data(client, prompt_variants, output_path, online):
    dataSet = get_eval_data_set()
    evalInput = ""
    for data in dataSet:
        for prompt in prompt_variants.keys():
            response = await client.post(
                "/chat/stream",
                json={
                    "messages": [
                        {"role": "user", "content": data["query"]},
                    ],
                    "featureFlagDisabled": True,
                    "promptVariant": prompt,
                },
            )
            assert response.status_code == 200
            result = await response.get_data() if not online else response.text
            answer = ""
            for line in result.splitlines():
                answer += json.loads(line).get("delta", {}).get("content", "") or ""
            description = {"context": {"system-prompt": prompt}}
            input = {
                "id": str(uuid.uuid4()),
                "description": json.dumps(description),
                "query": data["query"],
                "response": answer,
                "ground_truth": data["ground-truth"],
                "context": prompt_variants[prompt],
            }
            evalInput += json.dumps(input) + "\n"

    with open(output_path, "w") as file:
        file.write(evalInput)


# Call local chat stream endpoint with the eval data set/variant set
# Output is useful for testing variants with AI evaluation on offline setup
@pytest.mark.asyncio
async def test_ai_evaluation_offline(eval_client):
    prompt_variants_response = await eval_client.get("/prompt-variants")
    assert prompt_variants_response.status_code == 200
    prompt_variants = json.loads(await prompt_variants_response.get_data())

    output_path = os.getenv("EVAL_INPUT_FILE_PATH") or "evaluation-input-offline.jsonl"
    await evaluate_data(eval_client, prompt_variants, output_path, online=False)


# Call prod chat stream endpoint with the eval data set/variant set
# Output is useful for testing variants with AI evaluation on online endpoint
@pytest.mark.asyncio
async def test_ai_evaluation_online():
    base_url = os.getenv("SERVICE_ACA_URI")
    assert base_url, "SERVICE_ACA_URI environment variable is not set"

    async with httpx.AsyncClient(base_url=base_url, timeout=30.0) as client:
        prompt_variants_response = await client.get("/prompt-variants")
        assert prompt_variants_response.status_code == 200
        prompt_variants = prompt_variants_response.json()

        output_path = os.getenv("EVAL_INPUT_FILE_PATH") or "evaluation-input-online.jsonl"
        await evaluate_data(client, prompt_variants, output_path, online=True)


# Call prod chat stream endpoint with the eval data set for N times
# Can be used to generate test data for performance validation and experiment scorecards
@pytest.mark.asyncio
async def test_generate_chat_data_online():
    base_url = os.getenv("SERVICE_ACA_URI")
    assert base_url, "SERVICE_ACA_URI environment variable is not set"
    dataSet = get_eval_data_set()
    n_replicates = 3  # increase this value to generate more data
    n_retries = 3  # number of retries upon error
    async with httpx.AsyncClient(base_url=base_url, timeout=30.0) as client:
        for _ in range(n_replicates):
            for data in dataSet:
                for attempt in range(n_retries):  # Retry upon error
                    try:
                        response = await client.post(
                            "/chat/stream",
                            json={"messages": [{"role": "user", "content": data["query"]}]},
                        )
                        assert response.status_code == 200
                        break  # Exit the retry loop if the request is successful
                    except (httpx.RequestError, AssertionError) as e:
                        if attempt == n_retries - 1:  # If it's the last attempt, raise the exception
                            raise e
                        await asyncio.sleep(1)  # Wait for 1 second before retrying
