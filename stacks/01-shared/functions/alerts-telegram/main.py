"""Forwards CloudWatch alarm and EventBridge events to Telegram."""

import json
import os
import urllib.request

import boto3

_credentials = None


def _telegram():
    global _credentials
    if _credentials is None:
        secret = boto3.client("secretsmanager").get_secret_value(SecretId=os.environ["TELEGRAM_SECRET_ARN"])
        _credentials = json.loads(secret["SecretString"])
    return _credentials


def _alarm_text(event):
    alarm = event["alarmData"]
    lines = [f"{alarm['state']['value']}: {alarm['alarmName']}"]
    description = alarm.get("configuration", {}).get("description")
    if description:
        lines.append(description)
    lines.append(alarm["state"].get("reason", ""))
    return "\n".join(lines)


def _event_text(event):
    detail = event.get("detail", {})
    if "eventName" in detail:
        who = detail.get("userIdentity", {}).get("arn", "unknown")
        target = json.dumps(detail.get("requestParameters") or {})
        return f"{event.get('detail-type')}: {detail['eventName']}\nby {who}\n{target}"
    return f"{event.get('detail-type', 'event')}\n{json.dumps(event)[:3000]}"


def handler(event, _context):
    text = _alarm_text(event) if "alarmData" in event else _event_text(event)
    text = f"[{event.get('account', event.get('accountId', ''))} {event.get('region', '')}] {text}"
    telegram = _telegram()
    body = json.dumps({"chat_id": telegram["chat_id"], "text": text[:4000]}).encode()
    request = urllib.request.Request(
        f"https://api.telegram.org/bot{telegram['bot_token']}/sendMessage",
        data=body,
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(request, timeout=10) as response:
        response.read()
