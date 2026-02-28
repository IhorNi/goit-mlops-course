import json
import logging

logger = logging.getLogger()
logger.setLevel(logging.INFO)


def lambda_handler(event, context):
    logger.info("Validating data...")
    logger.info("Input: %s", json.dumps(event))
    return {"status": "validated", "input": event}