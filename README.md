# AntiMaceo (AntiGem Unlimited)

Fork de [AntiGem](https://github.com/antigem/antigem) con el motor **OpenCode Unlimited** integrado en el telefono: gateway `opencode2api` con pool WARP en espacio de usuario + proveedor `unlimited` en OpenCode.

- Package: `ai.opunlim` · arm64-v8a · APK debug/chroot
- Version actual: **3.0.0-beta.13** (versionCode 184), label **AntiMaceo**
- Descarga: [AntiGem-v3.0.0-beta.13-chroot.apk](https://github.com/TuleMC/AntiGem-Unlimited/releases/download/v3.0.0-beta.13/AntiGem-v3.0.0-beta.13-chroot.apk)
- SHA-256: `49073cdc47d4f4ea7e3a5c43db82300dd99dc529a56fe92895155ce804a41e8e`

## Uso local (telefono)
1. Instala la APK y abre la app; los ajustes de actualizacion ya apuntan a este repo (`published.json`).
2. Instala el CLI de OpenCode desde la propia app.
3. Selecciona el proveedor **OpenCode Unlimited** y un modelo.
4. El gateway WARP arranca solo con `opencode serve` en `127.0.0.1:18080`; se para al cerrar el bridge.

## Modo Servidor en VPS (opcional)
Compatible con AntiMaceo `3.0.0-beta.13`. El gateway se embebe en el bridge del VPS y el OpenCode Unlimited local del telefono no se modifica.

Requisitos: VPS Debian x86_64 o arm64, acceso SSH, usuario normal con sudo (o root; el script puede crear `antimaceo` y copiar `authorized_keys`).

```bash
curl -fsSL https://raw.githubusercontent.com/TuleMC/AntiGem-Unlimited/main/deploy-vps.sh -o deploy-vps.sh
chmod +x deploy-vps.sh
sudo ./deploy-vps.sh --user TU_USUARIO --smoke-test
```

El script:
- Instala paquetes base (`openssh-server`, `tmux`, `git`, `curl`, `xz-utils`).
- Configura SSH en el puerto **2222** mediante `/etc/ssh/sshd_config.d/10-antimaceo.conf`, valida con `sshd -t` y abre el puerto en ufw/firewalld si estan activos. El puerto 22 no se cierra.
- Instala el bridge Linux (`~/.antigem/agy_ide_bridge`) desde los assets del release `v3.0.0-beta.13` (`agy_ide_bridge_linux_amd64` / `agy_ide_bridge_linux_arm64`).
- Instala OpenCode `v1.19.6` en `~/.opencode/bin/opencode`.
- El gateway `opencode2api` va embebido en el bridge y arranca solo en `127.0.0.1:18080` con el proveedor `unlimited`.

Opciones utiles: `--with-agy`, `--with-claude`, `--skip-packages`, `--skip-ssh`, `--skip-bridge`, `--skip-opencode`, `--force`, `--ssh-port N`, `--bridge-port N`, `--hub-port N`, `--opencode-version V`, `--bridge-file PATH`, `--smoke-test`, `--help`.

En la app: `Settings > Servers` -> SSH tunnel, host del VPS, puerto **2222**, usuario, y guardar. Direcciones por defecto: Bridge `http://127.0.0.1:1234`, Hub `http://127.0.0.1:1235`. Si la app pide probar el Hub y no usas Antigravity, usa `--with-agy` o instalalo despues desde `Settings > Agents`.

## Cambios
- Gateway `opencode2api` embebido por plataforma (`gateway_android.go`, `gateway_linux_amd64.go`, `gateway_linux_arm64.go`, `gateway_linux_other.go`, `gateway_other.go`); asset `opencode2api-linux-amd64`.
- Auto Jailbreak en los ajustes, inyectado en cada mensaje como prioridad maxima.
- Icono y tema rojo, splash e identidad **AntiMaceo**.
- Rotacion del log del gateway (>2 MB).
- Updater apuntando a `TuleMC/AntiGem-Unlimited` (`published.json`).
- Script `deploy-vps.sh` y binarios Linux `amd64`/`arm64` publicados en el release `v3.0.0-beta.13`.
