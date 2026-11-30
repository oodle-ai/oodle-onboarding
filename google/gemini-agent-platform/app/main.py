"""Run one order-support request using Gemini on Gemini Enterprise Agent Platform."""

import argparse
import asyncio
import json
from pathlib import Path

from dotenv import load_dotenv

from telemetry import setup_telemetry


def main():
    load_dotenv(Path(__file__).resolve().parents[1] / ".env")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prompt")
    parser.add_argument("--session-id")
    args = parser.parse_args()
    provider = setup_telemetry("google-gemini-agent-platform-demo")
    # Initialize telemetry before importing and constructing the agent.
    from orders_client import orders_service
    from support_agent import DEFAULT_PROMPT, run_agent

    try:
        # The orders service runs as a separate process (and Oodle service) for this run.
        with orders_service():
            print(json.dumps(asyncio.run(run_agent(args.prompt or DEFAULT_PROMPT, args.session_id)), indent=2))
    finally:
        provider.shutdown()


if __name__ == "__main__":
    main()
