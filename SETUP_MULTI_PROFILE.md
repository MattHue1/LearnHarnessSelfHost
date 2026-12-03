# Three-profile self-hosting with Docker and Pangolin

This deployment runs one LearnHarness image as three isolated application instances. Each profile has its own chats, knowledge graph, settings, plugins, review history, model connections, credentials, and course files.

There is intentionally no in-app profile selector. LearnHarness is a trusted-local, single-profile application: a selector in the browser would not create an authorization boundary. Pangolin decides which authenticated user can reach each profile, and Docker supplies the storage and filesystem boundary.

## Architecture

| Pangolin resource | Local destination | Container service | Persistent profile folder |
| --- | --- | --- | --- |
| Profile 1 | `127.0.0.1:3001` | `profile-1` | `profiles/profile-1/` |
| Profile 2 | `127.0.0.1:3002` | `profile-2` | `profiles/profile-2/` |
| Profile 3 | `127.0.0.1:3003` | `profile-3` | `profiles/profile-3/` |

All three services use the same read-only application image. Only their mounted profile folders differ.

```text
profiles/
  profile-1/
    data/    # chats, graph, settings, prompts, plugin records
    auth/    # API keys and subscription credentials
    files/   # this learner's course files, mounted read-only
  profile-2/
    data/
    auth/
    files/
  profile-3/
    data/
    auth/
    files/
```

The complete `profiles/` directory is ignored by Git. Never commit it.

## Requirements on the new laptop

- Windows 11 with current updates
- Git
- Docker Desktop using Linux containers
- A Pangolin organization and Pangolin Site that can reach this laptop
- Three Pangolin users or roles
- Three DNS names, one for each private or authenticated HTTPS resource

The Docker image uses the project's documented Node 26 build environment internally. Node does not need to be installed on the host.

## 1. Clone and configure

Open PowerShell:

```powershell
git clone https://github.com/MattHue1/LearnHarnessSelfHost.git
Set-Location LearnHarnessSelfHost
Copy-Item .env.example .env
```

Edit `.env` and replace the three example domains with the exact hostnames configured in Pangolin:

```dotenv
PROFILE_1_HOST=learn-alice.example.com
PROFILE_2_HOST=learn-bob.example.com
PROFILE_3_HOST=learn-carol.example.com

PROFILE_1_PORT=3001
PROFILE_2_PORT=3002
PROFILE_3_PORT=3003
```

`LH_ALLOWED_HOSTS` is populated from these values. LearnHarness will reject an unexpected host header even when the request reaches the container. If one profile needs multiple trusted aliases, use a comma-separated value with no wildcard:

```dotenv
PROFILE_1_HOST=learn-alice.example.com,learn-alice.internal
```

## 2. Create the isolated profile folders

```powershell
$profiles = 'profile-1', 'profile-2', 'profile-3'
foreach ($profile in $profiles) {
    New-Item -ItemType Directory -Force "profiles/$profile/data" | Out-Null
    New-Item -ItemType Directory -Force "profiles/$profile/auth" | Out-Null
    New-Item -ItemType Directory -Force "profiles/$profile/files" | Out-Null
}
```

Place each learner's PDFs, transcripts, notes, and other course files only in that learner's `files` folder. Inside LearnHarness those files appear under `/course-files`.

On a Linux Docker host, make the writable folders owned by the image's `node` user before first launch:

```sh
mkdir -p profiles/profile-{1,2,3}/{data,auth,files}
sudo chown -R 1000:1000 profiles/profile-{1,2,3}/data profiles/profile-{1,2,3}/auth
```

## 3. Build and start the profiles

```powershell
docker compose config
docker compose up -d --build
docker compose ps
```

The first build downloads dependencies and builds LearnHarness and its core plugins. Later starts reuse the image.

Test locally on the Docker host before configuring Pangolin:

- Profile 1: `http://127.0.0.1:3001`
- Profile 2: `http://127.0.0.1:3002`
- Profile 3: `http://127.0.0.1:3003`

The ports are bound to `127.0.0.1`, not every network interface. Other computers cannot bypass Pangolin by connecting directly to these ports.

Useful commands:

```powershell
docker compose ps
docker compose logs -f profile-1
docker compose restart profile-2
docker compose stop
docker compose start
docker compose down
```

`docker compose down` removes the containers and network but preserves the bind-mounted `profiles/` data. Do not add `--volumes` to cleanup commands unless you have verified what will be removed.

## 4. Configure Pangolin

Create three separate HTTP/HTTPS resources. Give each resource a different hostname and grant it only to the corresponding Pangolin user or role.

### Pangolin connector runs directly on this laptop

Use these destinations:

| Resource | Destination |
| --- | --- |
| Profile 1 | `http://127.0.0.1:3001` |
| Profile 2 | `http://127.0.0.1:3002` |
| Profile 3 | `http://127.0.0.1:3003` |

### Pangolin connector runs in another Docker container on this laptop

The connector's `127.0.0.1` is its own container, not the Windows host. Either configure it to reach the published host ports through `host.docker.internal`, or connect it to this Compose network:

```powershell
docker network connect learnharness-selfhost_default <pangolin-site-container-name>
```

After joining the network, use the Compose service names as destinations:

| Resource | Destination |
| --- | --- |
| Profile 1 | `http://profile-1:3000` |
| Profile 2 | `http://profile-2:3000` |
| Profile 3 | `http://profile-3:3000` |

Do not use a public raw TCP/UDP Pangolin resource. Those resource types do not apply Pangolin's HTTP authentication and access policies.

For the strongest boundary, use three Pangolin private HTTP resources. Each learner installs the Pangolin client and receives access only to their resource. Authenticated public HTTPS resources can avoid the client requirement, but the proxy endpoint is publicly reachable and must always require Pangolin authentication and MFA.

## 5. Configure each LearnHarness profile

Open each profile through its own Pangolin URL and configure it independently:

1. Open **Settings → Providers**.
2. Connect that learner's own ChatGPT account or provider API keys.
3. Select Strong, Cheap, and Vision models.
4. Enable the desired core plugins.
5. Add `/course-files` to the profile's permitted source folders if file-access restrictions are enabled.

Do not connect one person's ChatGPT account inside another profile. Work and Codex usage is associated with the connected account, and each container stores its subscription credentials separately under its own `auth/` folder.

## Security checklist

- Assign one Pangolin user or role to each resource; do not grant a shared role access to all three unless intended.
- Require MFA in Pangolin or the configured identity provider.
- Keep the host port bindings on `127.0.0.1`.
- Do not forward ports 3001–3003 on the router.
- Do not expose the containers directly with `0.0.0.0` host bindings.
- Keep course files in the correct profile's `files/` directory.
- Never share or commit `profiles/*/auth`.
- Keep Docker Desktop, Pangolin, the host OS, and this repository updated.
- Review container health with `docker compose ps` after restarts or updates.

Pangolin protects network access; it does not turn a shared LearnHarness instance into a multi-user application. The three-container layout is the user-isolation boundary.

## Backup and restore

Stop the services before taking a consistent filesystem backup:

```powershell
docker compose stop
Compress-Archive -Path profiles -DestinationPath "learnharness-profiles-backup.zip"
docker compose start
```

The backup contains credentials and private learning records. Encrypt it, restrict access to it, and never commit it.

To restore on another laptop:

1. Clone this repository and copy `.env.example` to `.env`.
2. Stop the services if they are running.
3. Restore the `profiles/` directory into the repository root.
4. Run `docker compose up -d --build`.
5. Verify every profile and Pangolin access rule separately.

## Update LearnHarness

Git remotes are local configuration and are not copied by `git clone`. Add the official repository as `upstream` once, then review upstream changes before merging them:

```powershell
git remote add upstream https://github.com/amosblomqvist/learnharness.git
git fetch upstream
git merge upstream/main
docker compose up -d --build
docker compose ps
```

If `upstream` already exists, do not add it again; confirm it with `git remote -v`.

Back up `profiles/` before an update. All three profiles use the rebuilt image, while their mounted learning records and credentials remain separate.

## Troubleshooting

### `This host name is not allowed`

The hostname in the browser does not exactly match the corresponding `PROFILE_N_HOST` value. Update `.env`, then recreate that service:

```powershell
docker compose up -d --force-recreate profile-1
```

### Container is unhealthy

```powershell
docker compose ps
docker compose logs --tail=200 profile-1
```

Confirm that the mounted `data/` and `auth/` directories are writable by UID/GID 1000 on a Linux host.

### Pangolin returns an upstream error

- When Pangolin runs on the host, target `127.0.0.1:3001`, `3002`, or `3003`.
- When its connector is in Docker, do not target the connector container's `127.0.0.1`. Join the Compose network and use `profile-1:3000`, `profile-2:3000`, or `profile-3:3000`.
- Confirm the LearnHarness container is healthy before debugging Pangolin.

### Local pages work but model calls fail

Provider credentials and model selections are profile-specific. Open that profile's **Settings → Providers**, verify its connection, and confirm background use is enabled when the selected subscription transport requires it.
