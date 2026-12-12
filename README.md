# GitGlass

App en SwiftUI para ver tu cuenta de GitHub con una estética Liquid Glass (iOS 26): perfil, repositorios, actividad y ajustes.

- SwiftUI + Liquid Glass (iOS 26), objetivo **iOS 26.0**
- Cuatro tabs: **Perfil**, **Repos**, **Actividad**, **Ajustes**
- El token de GitHub se pega en **Ajustes** y se guarda en el Keychain del dispositivo (no queda embebido en la app)
- El workflow de `.github/workflows/ios-build.yml` compila en cada push; el `.ipa` firmado se genera solo a mano

Para compilar el `.ipa` se necesita una cuenta de desarrollador de Apple con su certificado y provisioning profile.

## Versión de macOS (Intel)

El repo incluye también una app **nativa de macOS** que comparte el mismo código de GitHub y la misma interfaz (sidebar nativa, fondo personalizado y token). No pasa por ningún traductor.

- Requisitos: **macOS 26 (Tahoe)** y las **Command Line Tools** (`xcode-select --install`). No hace falta Xcode ni cuenta de desarrollador.
- Compila en x86_64 por defecto; para Apple Silicon, `ARCH=arm64 ./build-macos.sh`.

```bash
./build-macos.sh
open build/GitGlass.app

# Instalarla en ~/Applications
INSTALL=1 ./build-macos.sh
```

- El workflow `macos-build.yml` compila el `.app` para **x86_64** y **arm64** en cada push a `main` y lo deja como artifact en Actions (también se puede lanzar a mano con *Run workflow*). Al descargarlo, macOS puede ponerle cuarentena: `xattr -dr com.apple.quarantine GitGlass.app`.
- El PAT se guarda en `~/Library/Application Support/GitGlass/github-pat` con permisos `0600` (solo tu usuario), no en el llavero. El botón **Borrar** de Ajustes lo elimina.
- El fondo se guarda en `~/Library/Application Support/GitGlass/customBackground.jpg`.
- La app se firma ad hoc: sirve para este Mac, no está notarizada para distribuirla a otros.
- Se puede seguir compilando la app iOS con Xcode/CI sin tocar nada: los cambios de macOS están bajo `#if os(macOS)`.

## Qué muestra cada pestaña

**Perfil**
- Cabecera con avatar, nombre, bio, seguidores y stats de **repos, estrellas y forks** de tus repos (los de tu cuenta y los de tus organizaciones; se excluyen los repos de otras personas donde solo colaboras).
- Mapa de calor del **último año**: `1248` contribuciones en la cuenta de ejemplo, con detalle al tocar un día.
- Chips de commits, issues y PRs del año, y **total histórico de commits** desde que se creó la cuenta (se calcula sumando ventanas de un año con GraphQL, porque la API no admite ventanas mayores; se cachea 24 h).
- **Fijados**: los pins reales del perfil de GitHub (`pinnedItems`), incluidas las organizaciones.

**Repos**
- Segmentado **Míos / Colaboraciones / Favoritos**.
- Orden por **último push**, **estrellas** o **nombre**, ascendente o descendente.
- Búsqueda en vivo por nombre, `owner/repo`, descripción o lenguaje.
- Punto de color **oficial de GitHub** por lenguaje (tabla de linguist completa, 724 colores, sin red; gris `#8b949e` si el lenguaje no tiene color).
- Corazón para favoritos (se guardan en `UserDefaults`, formato compatible con versiones anteriores).

**Actividad**
- **Commits**: tus commits recientes vía `search/commits` (trae mensaje, fecha, repo y privados).
- **Issues** y **PRs**: los abiertos de los repos que declaran alguno (`open_issues_count > 0`).

**Ajustes**
- Token, fondo personalizado con **control de brillo** (−60 % a +60 %), versión y enlaces.

## Token de GitHub

- Tiene que ser un **PAT clásico** (`Settings → Developer settings → Tokens (classic)`) con el scope **`repo`** (opcionalmente `read:org`).
- Los token **fine-grained** están limitados a **un solo propietario**: si se crean con tu cuenta como *resource owner* solo ven tus repos, y los de una organización no aparecen. Para ese modelo haría falta un token por propietario y soporte en la app, que hoy no existe.
- Si la organización usa **SAML SSO**, hay que autorizar el token desde la página de la organización.

## API que se usa

| Dato | Endpoint |
|---|---|
| Perfil, orgs | `GET /user`, `GET /user/orgs` |
| Repos (propios + orgs + colaboraciones) | `GET /user/repos?affiliation=owner,collaborator,organization_member&sort=pushed` |
| Mapa de calor y totales del año | `POST /graphql` → `contributionsCollection` |
| Histórico de commits | `POST /graphql` en ventanas de 1 año (máx. 20) |
| Pins | `POST /graphql` → `pinnedItems(first: 6)` |
| Últimos commits del feed | `GET /search/commits?q=author:LOGIN&sort=committer-date` |
| Issues y PRs | `GET /repos/{owner}/{repo}/issues?state=open` |

Detalles que cuesta descubrir:

- `/users/{login}/events` ya **no** incluye el array de commits en `PushEvent`, así que no sirve para un feed con mensajes (sí trae `before`/`head`).
- `contributionsCollection` no admite ventanas de más de un año: el histórico se suma año a año.
- Los commits se piden en tandas de 5 y los repos se paginan con el header `Link`, para no activar el *secondary rate limit*.

## Archivos necesarios para firmar

- `Development.p12` — certificado de firma (cifrado con contraseña)
- `Development.mobileprovision` — provisioning profile ligado a tu dispositivo

Ambos se generan desde la cuenta de desarrollador de Apple (o un servicio de firma).

## Secrets y variables (Settings → Secrets and variables → Actions)

**Secrets:**

| Nombre | Valor |
|---|---|
| `APPLE_CERT_BASE64` | el `.p12` en base64 (`base64 -w0 Development.p12`) |
| `PROFILE_BASE64` | el `.mobileprovision` en base64 (`base64 -w0 Development.mobileprovision`) |
| `PROFILE_UUID` | UUID del perfil (aparece en `security cms -D -i Development.mobileprovision`) |
| `CERTIFICATE_NAME` | nombre del certificado (ej. `iPhone Developer: Created via API (XXXXXXXXXX)`) |
| `CODE_SIGN_IDENTITY` | el mismo nombre del certificado |
| `APPLE_CERT_PASSWORD` | contraseña del `.p12` |
| `KEYCHAIN_PASSWORD` | contraseña del keychain temporal del runner (puede ser cualquiera) |

El Personal Access Token de GitHub **no** es un secret del workflow: se pega directamente en la app (pestaña Ajustes) y se guarda en el Keychain del dispositivo, por lo que no queda embebido en el binario. Debe ser un **PAT clásico con scope `repo`** (ver [Token de GitHub](#token-de-github)).

**Variables:**

| Nombre | Valor |
|---|---|
| `ENABLE_SIGNED_RELEASE` | `true` (habilita el job de firma en las ejecuciones manuales) |

Además, `PRODUCT_BUNDLE_IDENTIFIER` en el proyecto debe coincidir con el bundle ID autorizado por el provisioning profile.

## CI

- Runner **`macos-26`** con **Xcode 26.6** fijado (`env.XCODE_VERSION`), comprobando que existe antes de seleccionarlo.
- Se ejecuta en **cada push a `main`** y compila para simulador **sin firmar**.
- El job de firma solo corre con **`workflow_dispatch`** (Actions → Build GitGlass → Run workflow), así un push nunca genera un `.ipa`.
- Cambios solo en `README.md` no disparan el workflow.

Si algún día quieres usar Xcode 27, el label es `xcode-27` (macOS 27 + iOS 27 SDK); para esta app se mantiene la línea 26 para que el CI coincida con lo que se puede instalar en un Mac Intel.

## Estructura

```
Luminous/
  LuminousApp.swift      punto de entrada (iOS)
  ContentView.swift      las 4 tabs y la inyección de estado
  AppModel.swift         sesión compartida (perfil, repos, contribuciones, pins)
  Models.swift           modelos REST y GraphQL
  GitHubService.swift    REST + GraphQL, paginación y errores
  Stores.swift           token, favoritos y fondo
  Components.swift       tarjetas, fondo, estados y mapa de calor
  LanguageColors.swift   colores oficiales de GitHub por lenguaje (generado)
  ProfileView.swift
  RepositoriesView.swift
  ActivityView.swift
  SettingsView.swift

Mac/
  GitGlassMacApp.swift   punto de entrada (macOS)

build-macos.sh           compila GitGlass.app para macOS sin Xcode
```

## Licencia

MIT © 2026 Luminous418. Ver [LICENSE](LICENSE).
