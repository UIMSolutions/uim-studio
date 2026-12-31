# UIM Studio

UIM Studio is a Linux development environment for D. Edit, build, debug, benchmark, analyze and document projects in a browser or a desktop window. Compilers and programs run in a sandbox by default.

Version 0.2.0 is in development. Run locally on your own machine or host a private team on a [public HTTPS server](#public-https-server).

## Contents

[Quick start](#quick-start) · [Modes](#modes) · [Features](#features) · [Security](#security) · [Configuration](#configuration) · [API](#api) · [Development](#development) · [Architecture](#architecture) · [Roadmap](#roadmap) · [License](#license)

## Quick start

Install LDC or DMD and DUB. Studio also needs `/usr/bin/bwrap` (Bubblewrap), `/usr/bin/prlimit` and GDB to compile and debug programs. The first build downloads dependencies missing from the DUB cache.

```sh
dub build --compiler=ldc2
./bin/uim-studio
```

Open [http://127.0.0.1:8787](http://127.0.0.1:8787). The sample project is ready. Press F5 to open the build panel and F5 again to compile and run.

## Modes

| | Static | Server | Desktop | Flatpak |
| --- | --- | --- | --- | --- |
| Start | Serve `dist` | `./bin/uim-studio` | `./bin/uim-studio --desktop` | `flatpak run io.github.UIMSolutions.UIMStudio` |
| UI | Browser | Browser | Window | Window |
| Default address | Your choice | `127.0.0.1:8787` | `127.0.0.1:8788` | Internal only |
| Edit, search, export ZIP | Yes | Yes | Yes | Yes |
| Build, debug, measure, analyze | No | Yes | Yes | Yes |
| Access token | — | Optional locally | Always | Always |
| Isolation | — | Bubblewrap | Bubblewrap | Flatpak portal |

Projects live in the browser or window's localStorage, separately for each origin including its port. Use one tab at a time. Before clearing browser data, export a ZIP or save a server snapshot. ZIP import is not available yet.

### Static

No build or CDN required. Libraries and licenses are in `dist/vendor`.

```sh
python3 -m http.server 8080 --bind 127.0.0.1 --directory dist
```

Static checks cover JSON syntax, two package fields and a text pattern for the entry point. Comments can affect the result.

### Server

Use the database icon to save a snapshot or open one as a new project. Each snapshot requires a unique name. Studio adds a number if the project name is taken. Storage defaults to `data` on a filesystem that supports hard links.

#### Multiple users

Enable tenant accounts locally with

```sh
STUDIO_ACCOUNTS=true ./bin/uim-studio
```

The first local start creates `default/admin` and displays a generated password once unless you supply `STUDIO_ADMIN_PASSWORD` (minimum 10 characters). Public startup has stricter requirements.

| Role | Permissions |
| --- | --- |
| Member | Create personal projects and collaborate on shared ones |
| Admin | Also manage users, groups and all hosted projects in the tenant |
| Operator | Also create and disable tenants and administer their accounts. Other tenants' projects remain hidden in Studio. |

Use the shield in the left toolbar for administration. Disabling users or tenants revokes access immediately. Deleting a user transfers hosted projects to an admin and removes snapshots and tokens.

Browser projects, snapshots, GitHub tokens, builds and debuggers belong to individual users. Languages, snippets, templates, users, groups and hosted projects belong to a tenant.

#### Shared projects

In Collaboration, save the current project on the server and grant tenant users or groups read, write or manage rights. The highest applicable permission wins. Open shared projects from the project name at the top.

Ctrl+S uploads changes. Other users' changes appear within about ten seconds. Studio asks before overwriting conflicting edits. It does not merge simultaneous edits to the same file in real time.

#### Public HTTPS server

**Use a dedicated hostname and trusted team accounts.** Keep the listener on `127.0.0.1` behind a same-host HTTPS reverse proxy. Restrict access at the proxy with MFA or a VPN. Never forward a public port to the default local configuration.

1. Run as a dedicated unprivileged Linux user with a private persistent data directory. Install compilers under `/usr`. Limit CPU, memory, processes and disk space on the host.
2. Set the exact browser origin in lowercase without a trailing slash. Supply a unique random initial password of at least 16 bytes through a secret manager or the interactive Bash prompt below. Remove it from the service environment after initialization. Existing tenants keep their credentials.
3. Configure the [example Nginx virtual host](deploy/studio.nginx.conf) with your hostname and certificate paths. Preserve the original Host and Origin headers. Only expose HTTPS. Validate with `nginx -t` before reloading.
4. Verify that `/` redirects to login, unauthenticated API requests with the Studio header return 401 and the backend port is unreachable externally. Test login, project access and logout over HTTPS before inviting users.

```bash
export STUDIO_ACCOUNTS=true STUDIO_PUBLIC_URL=https://studio.example.org
export STUDIO_STORAGE_PATH=/var/lib/uim-studio
read -rsp 'Initial admin password: ' STUDIO_ADMIN_PASSWORD
export STUDIO_ADMIN_PASSWORD
./bin/uim-studio
unset STUDIO_ADMIN_PASSWORD
```

For later starts omit the password prompt and export. For direct TLS also set `STUDIO_ADDRESS=0.0.0.0`, `STUDIO_TLS_CERTIFICATE` and `STUDIO_TLS_KEY`. Match the public port to the listener or port mapping. Provide equivalent request limits and access controls.

**Upgrade note.** Any explicit `server.publicUrl` or address other than `127.0.0.1` activates public mode. Studio requires accounts, an HTTPS origin and HTTPS for GitHub. It refuses extra build mounts, shared read paths and program network access. Non-loopback listeners require their own TLS credentials. HSTS applies to this hostname for one year.

### Desktop

Install WebKitGTK 6.0 and GTK 4 (Ubuntu package `libwebkitgtk-6.0-4`). Server mode needs neither. Closing the window stops the server. Only one window can use a data directory at a time.

Data lives in `~/.local/share/uim-studio` and optional settings in `~/.config/uim-studio/config.json`. The window displays Studio only. Web links open in the browser and downloads prompt for a destination.

#### Folder projects

Click the project name and choose Open folder. The folder must contain `dub.json` or `dub.sdl`.

- Ctrl+S or the save icon writes to disk. Until then edits persist in the window across restarts.
- On focus, Studio detects external changes and asks before overwriting conflicts.
- Builds use a copy of the editor contents. Output stays outside the folder. Dependencies outside it, such as `path="../lib"`, are missing.
- Studio loads up to 240 text files totaling 896 KiB, prioritizing D sources. It skips hidden files, `node_modules`, links and binaries and reports missing files.
- Set `"access": {"folders": false}` to disable this feature. Local server mode defaults to disabled. Enabling it requires a token and manual path entry.

### Flatpak

The app includes LDC, DUB and GDB. Install the SDK and extensions once.

```sh
flatpak install --user flathub org.gnome.Sdk//51 org.freedesktop.Sdk.Extension.ldc//26.08 org.freedesktop.Sdk.Extension.llvm22//26.08
```

Build and run from `packaging/flatpak`.

```sh
flatpak-builder --user --install --force-clean build-dir io.github.UIMSolutions.UIMStudio.yml
flatpak run io.github.UIMSolutions.UIMStudio
```

To distribute a bundle, create it and install on the target machine. Flatpak downloads the runtime from Flathub.

```sh
flatpak-builder --force-clean --repo=repo build-dir io.github.UIMSolutions.UIMStudio.yml
flatpak build-bundle repo uim-studio.flatpak io.github.UIMSolutions.UIMStudio --runtime-repo=https://flathub.org/repo/flathub.flatpakrepo
flatpak install --user uim-studio.flatpak
```

By default the app cannot access the network or personal files except folders selected in the dialog. Under `~/.var/app/io.github.UIMSolutions.UIMStudio`, data lives in `data/uim-studio` and settings in `config/uim-studio/config.json`.

| Optional change | Command |
| --- | --- |
| Read local DUB packages | `flatpak override --user --filesystem=~/.dub/packages:ro io.github.UIMSolutions.UIMStudio` |
| Allow a directory in addition to `access.read` | `flatpak override --user --filesystem=~/Daten:ro io.github.UIMSolutions.UIMStudio` |
| Allow GitHub and `access.network` | `flatpak override --user --share=network io.github.UIMSolutions.UIMStudio` |
| Disable debugging | `flatpak override --user --disallow=devel io.github.UIMSolutions.UIMStudio` |
| Add DMD | `flatpak install --user flathub org.freedesktop.Sdk.Extension.dmd//26.08` |

### GitHub

In any non-static mode, click the project name and choose Open from GitHub. Public repositories allow anonymous reads. For private repositories or writes, save a token in Profile. In GitHub Settings → Developer settings → Personal access tokens, create a fine-grained token limited to the required repositories. Select the organization as resource owner where applicable. Grant Contents read access for reading, write access for commits and Workflows permission only for workflow changes. Password authentication is unavailable.

Ctrl+S prompts for a commit message and commits to the current or a new branch. Create pull requests on GitHub. On focus, Studio checks for new commits at most once a minute and prompts on conflicts. Commits preserve history. [Folder limits](#folder-projects) apply. Unloaded files stay unchanged. Submodules and Git LFS are not resolved. Token storage requires desktop mode, an access token or accounts.

## Features

Create projects from the project name at the top. Add files by relative path in Explorer. Project search shows up to 100 matches. Server tools appear in the left toolbar. Help (F1) and About are also available in static mode.

| Tool | Purpose |
| --- | --- |
| Build, run, debug | Select compiler and build type, arguments and standard input. Click beside a line number to set a breakpoint. |
| Benchmarks and profiling | Compare timings, expensive functions and allocations |
| Analysis | Explore modules, imports and declaration references |
| Documentation | Generate Markdown from Ddoc, download it or save as `docs/API.md` |
| Snippets | Insert code or create snippets from a selection |
| Templates | Turn projects into reusable templates |
| Languages | Define and select project languages |
| Collaboration | Host and share projects with account users and groups |
| Administration | Manage tenants, users and groups according to role |
| Profile | Manage GitHub token, change password and sign out |

Built-in languages, snippets and templates are read-only. Studio saves compiler and language choices in `uim-studio.json`.

### Highlighting and diagnostics

D, JavaScript and TypeScript highlighting uses naming conventions. Type names start with uppercase letters. Functions precede parentheses or D template arguments. Calls without parentheses may look like identifiers. Errors are red and warnings yellow. The last build's messages appear in Build, Problems and below the affected lines.

### Markdown

The toolbar and live preview follow the text. Project links open in the editor. The preview renders HTML as text and images as descriptions to avoid running scripts or contacting remote servers.

### Shortcuts

| Keys | Action |
| --- | --- |
| F1 | Help |
| F5 | Open Build, then compile and run |
| F9 | Toggle folding at cursor |
| Shift+F9 / Ctrl+F9 | Fold / unfold all |
| Shift+F12 | Find references |
| Ctrl+Space | Show snippets |
| Tab | Expand snippet or move to next placeholder |
| Ctrl+B / Ctrl+I / Ctrl+K | Markdown bold / italic / link |
| Esc | Finish snippet entry |

### Debug values

When paused, Build shows locals. Use + or the input field to add persistent project watches. Changed values are highlighted. Expand structs and classes to see fields including inherited fields of the runtime type. Studio displays `std.json.JSONValue` and vibe.d `Json` as up to 4,000 characters and arrays or associative arrays as up to 50 entries.

Watch names, fields and elements such as `order.items[0].name` or `data["list"][1]`. Calls and calculations are disabled to avoid side effects. Rich display needs GDB 12+ with Python. Otherwise GDB formatting applies. DMD may omit enum values.

### Benchmarks and profiling

A benchmark builds and times 3–100 whole-program runs per compiler after one uncounted warm-up. Timings inside the sandbox include process startup. All runs per compiler must fit within `build.buildTimeout`. Compare with the last measurement using the same build type and inputs until reload. Use the `bench` snippet for individual functions.

DMD and LDC report self time and calls per function. DMD also reports garbage collector allocation sites. Profiles require normal completion within `build.runTimeout`. Profiling adds overhead, so compare relative shares.

### Analysis

Name resolution uses no type inference. Ambiguous results are marked.

### Snippets and templates

`${1:Text}` marks a placeholder. Equal numbers change together. `${0}` marks the final cursor position. Templates use `{{name}}` for the project name and `{{module}}` for its D identifier. Saving a template automatically substitutes the name only in the package description.

### dub.json and dub.sdl

Build can convert between formats using DUB. Conversion loses comments and formatting. When both files exist, `dub.json` takes precedence.

## Security

The default listener is local. Studio does not encrypt stored project data or limit total storage. Never forward the local service without configuring [public mode](#public-https-server).

### Isolation

Bubblewrap (the Flatpak portal in Flatpak) isolates compilers, programs and debuggers from the home directory and network by default. Bubblewrap exposes the project, `/usr`, selected `/etc` files, configured build mounts and read-only `~/.dub/packages`. Keep sensitive dependencies out of this cache. DUB runs offline. Fetch dependencies beforehand with `dub fetch`.

Limits per command are 8 GiB address space, 512 MiB per file, 256 KiB output and configured timeouts. One operation runs per user, up to `build.parallel` overall. On Ubuntu 23.10+ AppArmor may require a profile for `/usr/bin/bwrap`.

**Warning:** `STUDIO_SANDBOX=off` runs compilers and programs with all privileges of the service user. Use only for trusted local code.

### Access grants

Local runs, debugging, benchmarks and profiles can opt into configured permissions. Compilers and tests cannot. Projects and templates cannot grant access.

```json
"access": {"network": false, "read": "~/Daten", "write": "/srv/ausgabe"}
```

Separate directories with colons. Paths are unchanged inside the program. System directories, Studio data and configuration are excluded. Network access includes local services, abstract sockets and potentially the X11 display. Local single-user network access requires a token.

### Access tokens

Without authentication, any local user or process can use Studio. `STUDIO_TOKEN=auto` generates a fresh token and prints the full address on startup. Protect that output. Custom tokens require at least 16 letters, digits or hyphens. Scripts use `Authorization: Bearer <token>`.

### Accounts

- Passwords use scrypt. After five failures the delay doubles up to five minutes. Behind a proxy, clients share the proxy address. Rate-limit logins at the edge as well. If the failure table fills, new login keys can be blocked until entries expire.
- Sessions expire after 12 idle hours, restart, password change or suspension. Public cookies use `__Host-`, Secure, HttpOnly and SameSite=Strict.
- Accounts require filesystem storage and sandboxing. They exclude tokens, folder editing and write grants. Local read and network grants apply to all tenants.
- All tenants share one process, operating system user and kernel. Separate mutually untrusted teams into independent virtual machines. Avoid running unreviewed code on the public host.
- Signing out leaves browser data on the device. Use separate browser profiles on shared machines.
- Studio provides neither an access audit log nor built-in MFA.

### GitHub tokens

Studio encrypts tokens with AES-256-GCM in `storage.path`. The key is in `secret.key` in the same directory. Reading the entire directory gives access to tokens. Keep the key separate from data backups and protect both. Studio never displays saved tokens or passes them to programs. It sends them only to the configured GitHub API.

## Configuration

Studio reads `config/default.json` or `STUDIO_CONFIG`. Desktop uses the user configuration unless overridden. Environment variables take precedence.

| Setting | Environment | Default | Values |
| --- | --- | --- | --- |
| `server.port` | `STUDIO_PORT` | 8787, Desktop 8788 | Port number |
| `server.tlsCertificate` | `STUDIO_TLS_CERTIFICATE` | empty | Certificate chain file, requires key |
| `server.tlsKey` | `STUDIO_TLS_KEY` | empty | Private key file |
| `server.token` | `STUDIO_TOKEN` | empty | `auto` or custom token |
| `server.address` | `STUDIO_ADDRESS` | `127.0.0.1` | Listener IP |
| `server.publicUrl` | `STUDIO_PUBLIC_URL` | empty | Exact HTTPS browser origin |
| `accounts.enabled` | `STUDIO_ACCOUNTS` | `false` | Boolean, always false on desktop |
| `accounts.adminPassword` | `STUDIO_ADMIN_PASSWORD` | empty | Initial password, required on first public start |
| `github.api` | `STUDIO_GITHUB_API` | `https://api.github.com` | GitHub Enterprise supports `https://…/api/v3` |
| `github.certificates` | `STUDIO_GITHUB_CERTIFICATES` | empty | Trusted certificate file, defaults to system trust |
| `access.network` | `STUDIO_ACCESS_NETWORK` | `false` | Boolean |
| `access.read` | `STUDIO_ACCESS_READ` | empty | Colon-separated directories |
| `access.write` | `STUDIO_ACCESS_WRITE` | empty | Colon-separated directories |
| `access.folders` | `STUDIO_ACCESS_FOLDERS` | `false`, Desktop `true` | Boolean |
| `storage.type` | `STUDIO_STORAGE` | `filesystem` | `filesystem` or `memory` |
| `storage.path` | `STUDIO_STORAGE_PATH` | `data` | Directory |
| `build.sandbox` | `STUDIO_SANDBOX` | `required` | `required` or `off` |
| `build.mounts` | `STUDIO_BUILD_MOUNTS` | empty | Colon-separated directories |
| `build.buildTimeout` | `STUDIO_BUILD_TIMEOUT` | 120 | 1–3600 seconds |
| `build.runTimeout` | `STUDIO_RUN_TIMEOUT` | 10 | 1–3600 seconds |
| `build.parallel` | `STUDIO_BUILD_PARALLEL` | 4 | 1–64 simultaneous operations across users |
| `logging.level` | `STUDIO_LOG_LEVEL` | `info` | `debug`, `info`, `warn`, `error` |

### Compilers

DMD, LDC and GDC are configured. Local compilers outside `/usr` need `build.mounts` and either PATH lookup or an absolute executable path. Add compilers under `compilers` and register their language first. Omitting `build` selects DUB.

```json
{"id": "gcc", "name": "GCC", "language": "c", "executable": "gcc",
 "build": ["{executable}", "-g", "-o", "{output}", "{sources}"]}
```

Supported placeholders are `{executable}`, `{mode}`, `{output}` and `{sources}`. An optional `test` command enables tests.

## API

Prefix all endpoints below with `/api/v1`. Send `X-UIM-Studio: 1` on API and `/ui/` requests. POST and PUT bodies in the API require `Content-Type: application/json`. Local example without authentication:

```sh
curl -H 'X-UIM-Studio: 1' http://127.0.0.1:8787/api/v1/compilers
```

With accounts, submit `tenant`, `user` and `password` as URL-encoded form fields to `POST /login` outside the API prefix. Reuse the returned session cookie. Public servers require the exact configured `Origin` on every method except GET and HEAD, including login and logout. Cross-site browser requests are rejected. The Studio header alone never authenticates a user.

```bash
# Bash, using a private cookie jar and a password read from the terminal
(
  set -eu
  origin=https://studio.example.org
  jar=$(mktemp)
  trap 'rm -f "$jar"' EXIT
  read -rsp 'Password: ' password
  printf '%s' "$password" | curl -fsS -o /dev/null -c "$jar" -H "Origin: $origin" \
    -d tenant=default -d user=admin --data-urlencode password@- "$origin/login"
  curl -fsS -b "$jar" -H 'X-UIM-Studio: 1' "$origin/api/v1/profile"
  curl -fsS -b "$jar" -H 'X-UIM-Studio: 1' -H "Origin: $origin" \
    -X POST "$origin/api/v1/session/logout"
)
```

| Request | Result |
| --- | --- |
| `GET /snapshots/` | Snapshot names |
| `GET /snapshots/{name}` | Project files |
| `POST /snapshots/{name}` | 201 created, 409 name taken |
| `POST /folders/read` | Read `path` and return `name`, `files`, `versions` and `skipped` |
| `POST /folders/write` | Updated `versions`, 409 on concurrent edits |
| `GET, POST /languages` | List or create languages |
| `PUT, DELETE /languages/{id}` | Update or delete a language |
| `GET, POST /snippets` | List or create snippets |
| `PUT, DELETE /snippets/{id}` | Update or delete a snippet |
| `GET, POST /templates` | List templates without files or create one |
| `GET, PUT, DELETE /templates/{id}` | Read with files, update or delete |
| `POST /templates/{id}/projects` | Generate files for project `name` |
| `POST /recipes` | Convert package format, 409 if unchanged |
| `GET /compilers` | Compiler availability and versions |
| `GET /sandbox` | Isolation and access grants |
| `POST /builds` | Build and program results with diagnostics |
| `POST /benchmarks` | Microseconds per compiler |
| `POST /profiles` | Most expensive functions, 400 for unsupported profiles |
| `POST /debug` | 201 session started, 422 build failed |
| `POST /debug/{session}/{command}` | Session after `next`, `step`, `finish`, `continue`, `pause`, `inspect` or `stop` |
| `PUT /debug/{session}/watches` | Session with updated `watches` |
| `POST /analysis` | Modules, declarations and issues |
| `POST /documentation` | Markdown documentation |

### Profile and GitHub

| Request | Result |
| --- | --- |
| `GET /profile` | Tenant, user, role and GitHub name or `null` |
| `PUT, DELETE /profile/github` | Validate and store `token` or remove it |
| `GET /github/repositories` | Repositories accessible to the token |
| `POST /github/branches` | Branches of `repository` |
| `POST /github/read` | Read `repository` and `branch` as for folder reads plus `commit`. Files omitted if `known` is current. |
| `POST /github/commit` | Commit `repository`, `branch`, `message` and `changes`. Use `target` for a new branch. |

### Accounts only

| Request | Result |
| --- | --- |
| `POST /session/logout` | End the current session |
| `PUT /profile/password` | Set `password` using `current` |
| `GET, POST /tenants` | List tenants or create with `id`, `name`, `admin`, `password` |
| `PUT /tenants/{id}` | Change name and `isDisabled` |
| `GET, POST /users` | List users or create with `id`, `name`, `password`, `role` |
| `PUT, DELETE /users/{id}` | Change or delete users. Roles are `member`, `admin` and `operator`. |
| `GET, POST /groups` | List groups or create with `id`, `name`, `members` |
| `PUT, DELETE /groups/{id}` | Change or delete a group |
| `GET, POST /projects` | List visible projects or create from `name` and `files` |
| `GET, DELETE /projects/{id}` | Read with files or delete |
| `GET /projects/{id}/state` | Metadata only. `revision` increases on every change. |
| `POST /projects/{id}/write` | Like `folders/write` without `path` |
| `PUT /projects/{id}/members` | Set `members` using `id`, `isGroup` and `right` (`read`, `write` or `manage`) |

Operators can select a different tenant for users and groups via `?tenant=`.

| Status | Meaning |
| --- | --- |
| 201 | Created |
| 400 | Invalid input |
| 401 | Missing or invalid credentials |
| 403 | Invalid Host, Origin, fetch metadata, missing Studio header or insufficient permissions |
| 404 | Unknown name |
| 409 | Duplicate name, ID or extension, built-in entry or concurrent change |
| 415 | Expected JSON |
| 503 | Compiler or sandbox unavailable, or another operation in progress |

### Data

| Object | Fields |
| --- | --- |
| Snapshot | Relative paths mapped to text |
| Language | `id`, `name`, `extensions`, `editorMode`, `fileTemplate` |
| Snippet | `id`, `name`, `language`, `prefix`, `text`. Omit language for all languages. |
| Template | `id`, `name`, `description`, `files` |
| Project | `name`, `files` |

Projects and snapshots allow 256 files and 1 MiB including JSON. Include `dub.json` or `dub.sdl`. Incomplete files can be saved.

`folders/write` accepts `path` and `changes`. Each change includes `file`, `content` and the base `version`. Omitting content deletes the file. `"force": true` overwrites concurrent changes.

Builds, benchmarks, profiles, debugging, analysis, documentation and recipes accept a project with these additional fields.

| Field | Endpoint | Meaning |
| --- | --- | --- |
| `compiler` | builds, profiles, debug | ID from `/compilers` |
| `action` | builds | `compile`, `run` or `test` |
| `compilers` | benchmarks | List of IDs |
| `runs` | benchmarks | 3–100, default 10 |
| `kind` | profiles | `time` or `memory` |
| `mode` | builds, benchmarks | `debug` or `release` |
| `arguments` | builds, benchmarks, profiles, debug | Program argument list |
| `input` | builds, benchmarks, profiles, debug | Standard input up to 64 KiB |
| `access` | builds, benchmarks, profiles, debug | `true` requests configured grants |
| `breakpoints` | debug | Locations such as `source/app.d:12` |
| `watches` | debug | Up to 50 expressions such as `item.data["list"][1]` |
| `format` | recipes | Target `json` or `sdl` |

## Development

| Directory | Contents |
| --- | --- |
| `source` | D server and desktop window |
| `views` | Diet templates for HTML fragments |
| `views/gdb` | Debugger script for inspecting D values |
| `dist` | Browser UI and libraries |
| `config` | Default settings |
| `packaging/flatpak` | Flatpak manifest and metadata |
| `tests` | UI and API tests |

### Tests

```sh
node --test tests/*.test.cjs             # Browser logic, Node.js 20+
sha256sum --check tests/vendor.sha256    # Vendor integrity
dub test --compiler=ldc2                 # Unit tests
python3 tests/snapshot_api.py            # Requires port 8787
python3 tests/studio_api.py              # GCC, GDB, Bubblewrap and a D compiler
python3 tests/accounts_api.py            # Accounts, public mode, sharing and mock GitHub. Requires OpenSSL.
```

Build before running Python tests. `studio_api.py` tests all available compilers. To run in parallel, use separate terminals with `STUDIO_TEST_COMPILERS=ldc2` and `STUDIO_TEST_COMPILERS=dmd`. CI tests current DMD and LDC. Flatpak packaging is outside CI.

Manual browser check in a separate profile:

1. Insert an x before the opening brace in the sample `dub.json`.
2. Check for invalid JSON in Problems. Reload and verify the error persists.
3. Remove the x and verify Problems clears.
4. Create another project, add a file under `source/domain` and open it via project search.
5. Export a ZIP and compare its contents with the project.

### Dependencies

Server dependencies include vibe.d 0.10.7, UIM Foundation 0.3.0, UIM Framework 26.12.4 and libdparse 0.25.1. The UI uses CodeMirror 5.65.20, Tabler 1.7.3, htmx 2.0.11, Lucide 0.468.0, fflate 0.8.2 and markdown-it 15.3.0.

After changing `dub.selections.json`, run `python3 update-dub-sources.py` in `packaging/flatpak`.

## Architecture

Studio uses hexagonal architecture under `source/uim/studio`. Domain rules are independent of HTTP, filesystems and compilers.

| Layer | Responsibility |
| --- | --- |
| `presentation` | JSON API (`rest`), htmx fragments (`web`), access control (`http`), window (`desktop`) |
| `application` | Use cases |
| `domain` | Rules without I/O |
| `ports` | External interfaces |
| `persistence`, `infrastructure` | File, compiler, debugger and parser adapters |
| `container.d` | Wires use cases to implementations |

See [UML.md](UML.md) for use cases, classes, sequences, states and deployment diagrams and [NAFv41.md](NAFv41.md) for the NATO Architecture Framework 4.1 description.

## Roadmap

Plans include semantic diagnostics via serve-d and LSP and a uim-developer integration limited to predefined actions.

## License

Apache License 2.0. See [LICENSE](LICENSE). Third-party licenses are included in `dist/vendor`.
