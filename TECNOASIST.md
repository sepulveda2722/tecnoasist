# TecnoAsist — fork de RustDesk

Cliente de soporte remoto de TecnoPC-CS, basado en [RustDesk](https://github.com/rustdesk/rustdesk)
(licencia AGPL-3.0). Este repositorio y su submódulo son públicos por esa licencia.

## Repositorios
| Repo | Rol |
|---|---|
| `sepulveda2722/tecnoasist` | Fork de `rustdesk/rustdesk`. Rama de trabajo: `mi-marca` |
| `sepulveda2722/tecnoasist-hbb_common` | Fork de `rustdesk/hbb_common` (submódulo `libs/hbb_common`). Rama: `tecnoasist-<version>` |

## Cambios respecto a upstream (mantenerlos MÍNIMOS y agrupados)
| Dónde | Qué | Fase |
|---|---|---|
| `libs/hbb_common/src/config.rs` | `RENDEZVOUS_SERVERS` -> `asist.tecnopccs.com`; `RS_PUB_KEY` -> clave del servidor | 3 |
| `.gitmodules` | URL del submódulo apunta al fork `tecnoasist-hbb_common` | 3 |
| `.github/workflows/tecnoasist-windows.yml` | Workflow PROPIO solo Windows x64 (no se toca `flutter-build.yml`). Incluye guardia que aborta si servidor/clave no son los de TecnoAsist | 3/5 |
| _(pendiente)_ | Nombre, iconos, textos, instalador | 4 |

La clave PRIVADA del servidor (`id_ed25519`) nunca va en el repositorio.

## Actualizar a una versión nueva de RustDesk (ej. 1.5.4)
```bash
git fetch upstream --tags
git checkout -b mi-marca-1.5.4 1.5.4          # tag limpio de upstream
git cherry-pick <commits de marca de mi-marca>  # o: git rebase --onto 1.5.4 1.5.3 mi-marca
git submodule update --init                    # trae el hbb_common que fija 1.5.4
cd libs/hbb_common
git checkout -b tecnoasist-1.5.4               # parte del commit que fija 1.5.4
git cherry-pick <commit de tecnoasist-1.5.3>   # reaplica servidor/clave
git push tecnoasist tecnoasist-1.5.4
cd ../.. && git add libs/hbb_common && git commit -m "actualizar a 1.5.4"
```
Después de actualizar, VERIFICAR siempre que `RENDEZVOUS_SERVERS` y `RS_PUB_KEY` siguen siendo los
nuestros antes de publicar un instalador (si no, el cliente apuntaría a los servidores de RustDesk).

### Historial de actualizaciones de base
- 1.5.3 -> 1.5.5 (2026-12-29): `git merge 1.5.5` sobre `mi-marca` (mejor que rebase: los conflictos se resuelven una vez).
  Submodulo: rama nueva `tecnoasist-1.5.5` con los commits de marca. Linux se empaqueta con `--no-drm`
  (upstream activa DRM por defecto y exige libdrmtap). Actualizar `VERSION` en los workflows tecnoasist-* y
  `.tecnoasist-base-version`. `Update webpki-roots` esta desactivado: revisar esa version en `Cargo.lock` cada vez.

## Aviso de version nueva
- Cada compilacion incrusta su etiqueta (`TECNOASIST_BUILD`, env de los workflows).
- Al publicar una version estable, el workflow de Windows sube `version.json`
  (`{"version":"<etiqueta>"}`) a la raiz de descargas.tecnopccs.com.
- La app (src/tecnoasist.rs `check_update`) lo compara con su etiqueta y muestra
  "Hay una nueva version" con el boton de descarga. Nunca consulta api.rustdesk.com.
- Las etiquetas `-test` no publican `version.json`.

## Android
- APK arm64 y armv7 (`TecnoAsist-ultima.apk` / `TecnoAsist-ultima-armv7.apk`).
- La app movil SOLO controla PCs: sin servicio de accesibilidad, captura de pantalla,
  ventana flotante ni arranque automatico (Play Protect/Samsung bloquean ese perfil).

## Registro de sesiones y notas de clientes (solo local, sin servidor de cuentas)
- Cada conexion saliente se anota al cerrarse en `tecnoasist-sesiones.csv` (carpeta de
  configuracion del usuario; `;` + BOM para Excel). Ajustes > General > Historial de sesiones.
  Codigo: src/tecnoasist.rs (`session_started`/`session_ended`), enganchado en src/client/io_loop.rs.
- "Editar nota" en Recientes/Favoritos: opcion de equipo `tecnoasist-note`, se muestra en la
  tarjeta y entra en la busqueda (peer_to_map la expone como `note`).

## Cuentas y consola (servidor propio)
- API/consola: https://asist.tecnopccs.com (rustdesk-api en el VPS; ver repo infra `servidor/api`).
- `src/tecnoasist.rs` `API_SERVER`; `get_api_server_` (src/common.rs) lo usa si no hay otro configurado.
- Submodulo: se quito `disable-account` de `HARD_SETTINGS` (cuentas activas).
- Libreta de direcciones y Grupos solo se muestran con sesion iniciada (peer_tab_model.dart).

## Monitor
- `tecnoasist-monitor.yml`: cada 15 min prueba 21115-21117 en asist.tecnopccs.com;
  abre el Issue "Servidor TecnoAsist caido" y lo cierra al volver.

## Versionado
Etiquetas propias `<version-rustdesk>-tecnoasist.<n>` (ej. `1.5.3-tecnoasist.1`).

## Compilar
- Prueba (solo artefactos, sin Release): `git tag 1.5.3-tecnoasist.0-test && git push origin 1.5.3-tecnoasist.0-test`
- Version publica (Release en GitHub, prerelease): `git tag 1.5.3-tecnoasist.1 && git push origin 1.5.3-tecnoasist.1`
- Los instaladores salen SIN FIRMAR (SmartScreen/antivirus avisaran) hasta contar con certificado de firma de codigo.
- Push de workflows desde git: `git -c credential.helper= -c 'credential.helper=!gh auth git-credential' push ...`
