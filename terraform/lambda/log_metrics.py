import json
import logging

logger = logging.getLogger()
logger.setLevel(logging.INFO)


def lambda_handler(event, context):
    logger.info("Logging metrics...")
    logger.info("Input: %s", json.dumps(event))
    return {"status": "metrics_logged", "input": event}