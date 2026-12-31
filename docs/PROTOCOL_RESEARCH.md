# CUKTECH 10 Ultra — protocol research notes

Research sources consulted on 2026-12-31:
- Blank2007/cuktech-ultra-tray: docs/protocol-research.md and docs/control-protocol.md
- kairui1108/cuktech-ble-server: src/cuktech_ble/protocol.py and src/cuktech_ble/controller.py
- cramqin/BLEBridge-Cuktech10-Ultra: README.md and FEATURES.md

## Confirmed device protocol

Device family: CUKTECH 10 GaN Charger Ultra, AD1204 / product ID 0x660E.
BLE service: Xiaomi MiOT FE95.
Characteristics: device info 001C, auth control 0010, auth data 0019, command send 001A, command receive 001B, firmware 0004.
Firmware version can be read without authentication.
Live telemetry and controls require a valid 12-byte (24 hex character) device token and the MiOT authentication exchange.
Session keys: HKDF-SHA256 with salt app_random + device_random, info mible-login-info, output 64 bytes; data frames use AES-128-CCM with a 4-byte tag.
MIoT properties use SIID 2. PIID 1..4 represent C1/C2/C3/A.
Port value is four bytes: state, hardware code, current in 0.1 A, voltage in 0.1 V. Power is current × voltage.
C1/C2 are pushed by the charger; C3/A require periodic GET polling according to the reference implementation.

## Safety constraints

- Do not parse encrypted notifications as plaintext.
- Do not display guessed watts, temperatures, or protocol labels as live measurements.
- Do not send port-control SET commands until authenticated and until the current port mask has been successfully read. PIID 16 is a bitmask; read-modify-write is required to avoid unexpectedly switching off other active ports.
- A SET acknowledgement alone is not proof of success; read the property back and verify it.
- The current iOS app only discovers FE95 and reads the public firmware characteristic. Full MiOT authentication, AES-CCM transport, telemetry, and controls are not yet integrated or verified on physical hardware.

## Implementation references

https://github.com/Blank2007/cuktech-ultra-tray
https://github.com/kairui1108/cuktech-ble-server
https://github.com/cramqin/BLEBridge-Cuktech10-Ultra
