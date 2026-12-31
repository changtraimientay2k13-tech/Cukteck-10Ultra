import base64
import hashlib
import json
import os
import random
import string
import time
from typing import Any
from urllib.parse import urlparse

import requests
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field

app = FastAPI(title="CUKTECH Mi Home Link", docs_url=None, redoc_url=None)

SERVERS = {
    "cn": "https://api.io.mi.com/app",
    "de": "https://de.api.io.mi.com/app",
    "us": "https://us.api.io.mi.com/app",
    "ru": "https://ru.api.io.mi.com/app",
    "tw": "https://tw.api.io.mi.com/app",
    "sg": "https://sg.api.io.mi.com/app",
    "in": "https://in.api.io.mi.com/app",
    "i2": "https://i2.api.io.mi.com/app",
}
HTTP_TIMEOUT = (5, 18)


def _agent() -> str:
    suffix = "".join(random.choices(string.ascii_uppercase + string.digits, k=11))
    miio = "".join(random.choices(string.ascii_uppercase + string.digits, k=6))
    return f"Android-7.1.1-1.0.0-ONEPLUS A3010-136-{suffix} MIIO/{miio}"


def _device_id() -> str:
    return "".join(random.choices(string.ascii_lowercase + string.digits, k=16))


def _is_xiaomi_url(value: str, allowed_hosts: set[str]) -> bool:
    try:
        parsed = urlparse(value)
        return parsed.scheme == "https" and parsed.hostname in allowed_hosts
    except Exception:
        return False


def _json_response(response: requests.Response) -> dict:
    try:
        return json.loads(response.text.replace("&&&START&&&", "").strip())
    except (ValueError, TypeError):
        return {}


def _nonce() -> str:
    raw = os.urandom(8) + (int(time.time() * 1000) // 60000).to_bytes(4, "big")
    return base64.b64encode(raw).decode()


def _signed_nonce(ssecurity: str, nonce: str) -> str:
    digest = hashlib.sha256(base64.b64decode(ssecurity) + base64.b64decode(nonce)).digest()
    return base64.b64encode(digest).decode()


def _rc4(key_b64: str, payload: bytes) -> bytes:
    key = base64.b64decode(key_b64)
    state = list(range(256))
    j = 0
    for i in range(256):
        j = (j + state[i] + key[i % len(key)]) & 255
        state[i], state[j] = state[j], state[i]
    i = j = 0
    # Xiaomi uses RC4-drop[1024].
    for _ in range(1024):
        i = (i + 1) & 255
        j = (j + state[i]) & 255
        state[i], state[j] = state[j], state[i]
        _ = state[(state[i] + state[j]) & 255]
    out = bytearray()
    for byte in payload:
        i = (i + 1) & 255
        j = (j + state[i]) & 255
        state[i], state[j] = state[j], state[i]
        out.append(byte ^ state[(state[i] + state[j]) & 255])
    return bytes(out)


def _signature(url: str, method: str, signed: str, params: dict) -> str:
    path = url.split("com", 1)[1].replace("/app/", "/")
    pieces = [method.upper(), path]
    pieces.extend(f"{key}={value}" for key, value in params.items())
    pieces.append(signed)
    return base64.b64encode(hashlib.sha1("&".join(pieces).encode()).digest()).decode()


def _encrypted_params(url: str, params: dict, ssecurity: str) -> tuple[dict, str]:
    nonce = _nonce()
    signed = _signed_nonce(ssecurity, nonce)
    params = dict(params)
    params["rc4_hash__"] = _signature(url, "POST", signed, params)
    encrypted = {
        key: base64.b64encode(_rc4(signed, str(value).encode())).decode()
        for key, value in params.items()
    }
    encrypted["signature"] = _signature(url, "POST", signed, encrypted)
    encrypted["ssecurity"] = ssecurity
    encrypted["_nonce"] = nonce
    return encrypted, nonce


def _cloud_call(session_data: dict, region: str, endpoint: str, data: dict) -> dict:
    base = SERVERS.get(region, SERVERS["cn"])
    url = f"{base}{endpoint}"
    fields, nonce = _encrypted_params(url, {"data": json.dumps(data, separators=(",", ":"))},
                                      session_data["ssecurity"])
    token = session_data["serviceToken"]
    cookies = {
        "userId": str(session_data["userId"]),
        "serviceToken": token,
        "yetAnotherServiceToken": token,
        "locale": "en_GB",
        "timezone": "GMT+08:00",
        "channel": "MI_APP_STORE",
    }
    headers = {
        "Accept-Encoding": "identity",
        "User-Agent": session_data.get("agent", _agent()),
        "Content-Type": "application/x-www-form-urlencoded",
        "x-xiaomi-protocal-flag-cli": "PROTOCAL-HTTP2",
        "MIOT-ENCRYPT-ALGORITHM": "ENCRYPT-RC4",
    }
    response = requests.post(url, headers=headers, cookies=cookies, params=fields,
                             timeout=HTTP_TIMEOUT)
    if response.status_code != 200:
        raise HTTPException(502, "Xiaomi Cloud từ chối yêu cầu. Hãy đăng nhập lại.")
    signed = _signed_nonce(session_data["ssecurity"], nonce)
    try:
        decoded = _rc4(signed, base64.b64decode(response.text))
        result = json.loads(decoded.decode("utf-8"))
    except Exception:
        raise HTTPException(502, "Không đọc được phản hồi Xiaomi Cloud.")
    if result.get("code") != 0:
        raise HTTPException(502, "Xiaomi Cloud không trả được danh sách thiết bị cho tài khoản này.")
    return result.get("result", {})


class QRStart(BaseModel):
    pass


class QRPoll(BaseModel):
    poll_url: str = Field(min_length=20, max_length=2048)
    cookies: dict[str, str] = Field(default_factory=dict)
    agent: str = Field(min_length=8, max_length=256)


class DeviceRequest(BaseModel):
    session: dict[str, Any]
    region: str = "cn"


@app.get("/api/health")
def health():
    return {"ok": True, "service": "cuktech-mi-home-link"}


@app.post("/api/xiaomi/qr/start")
def start_qr(_: QRStart):
    agent = _agent()
    device_id = _device_id()
    cookies = {
        "sdkVersion": "accountsdk-18.8.15",
        "deviceId": device_id,
    }
    url = "https://account.xiaomi.com/longPolling/loginUrl"
    params = {
        "_qrsize": "480",
        "qs": "%3Fsid%3Dxiaomiio%26_json%3Dtrue",
        "callback": "https://sts.api.io.mi.com/sts",
        "_hasLogo": "false",
        "sid": "xiaomiio",
        "serviceParam": "",
        "_locale": "en_GB",
        "_dc": str(int(time.time() * 1000)),
    }
    try:
        response = requests.get(url, params=params, headers={"User-Agent": agent},
                                cookies=cookies, timeout=HTTP_TIMEOUT)
        response.raise_for_status()
        data = _json_response(response)
    except requests.RequestException:
        raise HTTPException(502, "Không thể kết nối dịch vụ đăng nhập Xiaomi.")
    if (not data.get("loginUrl") or not data.get("lp")
            or not _is_xiaomi_url(data["loginUrl"], {"account.xiaomi.com"})
            or not _is_xiaomi_url(data["lp"], {"account.xiaomi.com"})):
        raise HTTPException(502, "Xiaomi không tạo được phiên QR hợp lệ. Thử lại sau.")
    cookies.update(response.cookies.get_dict())
    return {
        "login_url": data["loginUrl"],
        "poll_url": data["lp"],
        "cookies": cookies,
        "agent": agent,
        "expires_in": int(data.get("timeout", 300)),
    }


@app.post("/api/xiaomi/qr/poll")
def poll_qr(payload: QRPoll):
    if not _is_xiaomi_url(payload.poll_url, {"account.xiaomi.com"}):
        raise HTTPException(400, "Địa chỉ kiểm tra đăng nhập Xiaomi không hợp lệ.")
    try:
        response = requests.get(payload.poll_url, headers={"User-Agent": payload.agent},
                                cookies=payload.cookies, timeout=(4, 8))
    except requests.Timeout:
        return {"status": "pending", "cookies": payload.cookies}
    except requests.RequestException:
        raise HTTPException(502, "Lỗi kết nối khi kiểm tra đăng nhập Xiaomi.")
    updated_cookies = dict(payload.cookies)
    updated_cookies.update(response.cookies.get_dict())
    if response.status_code != 200:
        return {"status": "pending", "cookies": updated_cookies}
    data = _json_response(response)
    user_id = data.get("userId")
    ssecurity = data.get("ssecurity")
    location = data.get("location")
    if not user_id or not ssecurity or not location:
        return {"status": "pending", "cookies": updated_cookies}
    if not _is_xiaomi_url(location, {"sts.api.io.mi.com", "account.xiaomi.com"}):
        raise HTTPException(502, "Xiaomi trả về địa chỉ xác thực không hợp lệ.")
    try:
        location_response = requests.get(location, headers={"User-Agent": payload.agent},
                                         cookies=updated_cookies, timeout=HTTP_TIMEOUT,
                                         allow_redirects=False)
        if location_response.is_redirect:
            redirect = location_response.headers.get("Location", "")
            if not _is_xiaomi_url(redirect, {"sts.api.io.mi.com", "account.xiaomi.com"}):
                raise HTTPException(502, "Địa chỉ chuyển hướng Xiaomi không hợp lệ.")
            location_response = requests.get(redirect, headers={"User-Agent": payload.agent},
                                             cookies=updated_cookies, timeout=HTTP_TIMEOUT,
                                             allow_redirects=False)
        updated_cookies.update(location_response.cookies.get_dict())
        service_token = location_response.cookies.get("serviceToken") or updated_cookies.get("serviceToken")
    except requests.RequestException:
        raise HTTPException(502, "Đã xác nhận Xiaomi nhưng không lấy được phiên dịch vụ. Hãy thử đăng nhập lại.")
    if not service_token:
        raise HTTPException(502, "Xiaomi không cấp service token. Hãy thử đăng nhập lại.")
    return {
        "status": "authenticated",
        "session": {
            "userId": str(user_id),
            "ssecurity": ssecurity,
            "serviceToken": service_token,
            "agent": payload.agent,
        },
    }


@app.post("/api/xiaomi/devices")
def list_devices(payload: DeviceRequest):
    if payload.region not in SERVERS:
        raise HTTPException(400, "Vùng máy chủ Xiaomi không hợp lệ.")
    session_data = payload.session
    for key in ("userId", "ssecurity", "serviceToken"):
        if not session_data.get(key):
            raise HTTPException(400, "Phiên Xiaomi hết hạn. Hãy đăng nhập lại.")
    homes = _cloud_call(session_data, payload.region, "/v2/homeroom/gethome", {
        "fg": True, "fetch_share": True, "fetch_share_dev": True,
        "limit": 300, "app_ver": 7,
    })
    devices = []
    for home in homes.get("homelist", []):
        home_id = home.get("id")
        owner_id = home.get("uid", session_data["userId"])
        if home_id is None:
            continue
        result = _cloud_call(session_data, payload.region, "/v2/home/home_device_list", {
            "home_owner": owner_id,
            "home_id": home_id,
            "limit": 200,
            "get_split_device": True,
            "support_smart_home": True,
        })
        for device in result.get("device_info", result.get("list", [])):
            token = str(device.get("token") or "").lower()
            if len(token) == 24 and all(ch in "0123456789abcdef" for ch in token):
                devices.append({
                    "id": str(device.get("did", "")),
                    "name": str(device.get("name", "Thiết bị Xiaomi")),
                    "model": str(device.get("model", "")),
                    "mac": str(device.get("mac", "")),
                    "token": token,
                })
    return {"devices": devices}
