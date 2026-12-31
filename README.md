# AntiGem Unlimited

Fork de [AntiGem](https://github.com/antigem/antigem) (v3.0.0-beta.11) con el motor **OpenCode Unlimited** integrado en el telefono: gateway `opencode2api` con pool WARP en espacio de usuario (16 salidas IPv6) + proveedor `unlimited` (11 modelos free) en OpenCode.

- Package: `ai.opunlim` · arm64-v8a · debug + chroot
- Descarga: [AntiGemUnlimited.apk](https://github.com/TuleMC/AntiGem-Unlimited/releases/download/v3.0.0-beta.11/AntiGemUnlimited.apk)
- MD5: `966773f272171dec7b6b4aa9390789e7`

## Uso
1. Instala la APK y abre la app.
2. Instala el CLI de OpenCode desde la propia app (descarga la version v2).
3. Selecciona el proveedor **OpenCode Unlimited** y un modelo.
4. El gateway WARP arranca solo con `opencode serve` en `127.0.0.1:18080`; se para al cerrar el bridge.

## Cambios
- `agy_ide_bridge/pkg/opencode/gateway.go`: embebe `opencode2api` (Android cgo arm64 y Linux estatico), config WARP y CA bundle; lo arranca/para con el bridge.
- `providers.go` / `manager.go`: inyecta el proveedor `unlimited` en el config v2 de OpenCode.
