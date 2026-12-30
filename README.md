# Rabbit Ears for Synology
The Rabbit Ears media server as a Synology DSM 7.2+ package, its Package
Center source, and a Container Manager alternative.

------------------------------------------------------------------------
## What
- One package per CPU family: `x86_64` (Intel and AMD models) and `armv8`
  (64-bit ARM models such as the Realtek RTD1296 and RTD1619B). 32-bit ARM
  models are not supported. Synology's "What kind of CPU does my Synology NAS
  have?" lists each model's family.
- The server runs as the unprivileged package user `rabbit-ears`, on port
  8477 (TCP, and UDP for LAN discovery). Its database, images and caches live
  in the package's data folder, `@appdata/rabbit-ears` on the volume it is
  installed on, which upgrades keep.
- ffmpeg and ffprobe are built in (see Bundled tools): DSM's own ffmpeg is too
  old and lacks libx264 and libx265.
- A Rabbit Ears icon in the DSM main menu opens the server's web app.
- Clients find the server on the LAN through its UDP discovery reply. DSM has
  no `avahi-publish-service`, so the server does not advertise itself over
  Bonjour; a client that only browses Bonjour needs the address typed in.

------------------------------------------------------------------------
## Installing
Add the Package Center source for your NAS's CPU family once; Package Center
then installs and updates Rabbit Ears like any other package.
1. In DSM, open Package Center > Settings > Package Sources > Add, and enter
   one of:
   - `https://rabbitears-media.github.io/synology/x86_64/index.json`
   - `https://rabbitears-media.github.io/synology/armv8/index.json`
2. Under Community, install Rabbit Ears. DSM warns that the package is from a
   third party; accept.
3. The installer asks for the shared folder that holds your media, `video` by
   default, and gives the package read-only access to it. DSM creates the
   folder if it does not exist.
4. Open Rabbit Ears from the main menu, or `http://<nas>:8477`, and finish
   setup in the web app.

Without the source, download the `.spk` for your CPU family from this
repository's releases and use Package Center > Manual Install; it then gets no
updates.

To read media from another shared folder: Control Panel > Shared Folder >
select it > Edit > Permissions > choose "System internal user" > tick Read
only for `rabbit-ears` > Save. A library's folder must be readable by
`rabbit-ears`, or the server sees it as empty.

DSM refuses to install the package while another service holds port 8477. With
the DSM firewall on, allow "Rabbit Ears" under Control Panel > Security >
Firewall > Edit Rules.

Over SSH (Control Panel > Terminal & SNMP):
- Logs: `/var/packages/rabbit-ears/var/rabbit-ears.log`, and the previous
  run's in `rabbit-ears.log.1`.
- An admin locked out of every device gets a temporary password with
  `sudo -u rabbit-ears env
  RABBIT_EARS_DB=/var/packages/rabbit-ears/var/rabbit-ears.db
  /var/packages/rabbit-ears/target/bin/rabbit-ears reset-password <email>`.

------------------------------------------------------------------------
## Container Manager
The alternative to the package: the server's container image,
`ghcr.io/rabbitears-media/server`, which has its own ffmpeg.
1. In File Station, create `docker/rabbit-ears/data` (Container Manager
   creates the `docker` shared folder).
2. In Container Manager > Project > Create, set the path to
   `/volume1/docker/rabbit-ears`, choose "Create docker-compose.yml", and
   paste [container/compose.yaml](container/compose.yaml).
3. Adjust it before building:
   - `user`: the DSM account the server runs as, which must own `data` and
     read every media folder. `1026:100` is the first account DSM creates and
     the `users` group; `id <account>` over SSH prints another's.
   - `volumes`: one read-only line per media shared folder; the server sees
     each under `/media`.
   - `TZ`: your time zone.
4. Build; the server answers at `http://<nas>:8477`.

Host networking lets clients find the server on the LAN through its UDP
discovery reply, as with the package; it does not advertise over Bonjour
either. The port is the host's, so nothing else may hold 8477. Container
Manager's "Update" pulls a newer image.

------------------------------------------------------------------------
## Building
- Bash, GNU tar, `curl`, `jq`, `file`, `python3` and `shellcheck`; Docker
  for `make test-dsm`; `busybox` for the BusyBox parse in `make test-spk`.
  `make deps` names whatever is missing.
- `make build` packages the newest server release (`SERVER_VERSION=<x.y.z>`
  another) for each arch into `build/dist`. `BUILD_DIR` moves `build/`.
- `make test` runs every gate CI enforces: shellcheck, the release tooling's
  tests, a build, `make test-spk` (the packages' structure as DSM reads it)
  and `make test-dsm` (`test/dsm-sim.sh`: install, start, health, stop,
  upgrade and uninstall as the package user, in a BusyBox container laid out
  as DSM 7 lays out a package).
- No DSM runs off Synology hardware, so CI cannot run DSM itself: Package
  Center's install-time checks, its wizard, the `data-share` and
  `port-config` workers and the desktop icon are checked only on a NAS.

------------------------------------------------------------------------
## Releasing
`release.yaml` runs hourly and on demand. When main's CI is green and either
a server release is not yet packaged or what ships (`SHIPPED` in
`scripts/release-plan.sh`) changed since the last package of it, it builds
and tests both packages, tags the commit, publishes the GitHub release with
the packages, and puts the Package Center source on GitHub Pages. Run by hand
with nothing new, it republishes the source of the newest release.

A package's version is `<server version>-<build>`, the build being this
repository's commit count: DSM offers an update only for a higher version, so
a new server release raises the first part and a packaging change the second.
The tag is `v<version>`.

The workflow publishes the source through GitHub Pages, whose source must be
"GitHub Actions" (Settings > Pages). GitHub turns off a schedule after 60 days
without a commit to the repository; Actions > release > "Enable workflow"
turns it back on.

------------------------------------------------------------------------
## Bundled tools
`scripts/bundle.sh` pins each tool by the Docker Hub image tag and per-arch
layer digest it is taken from, and puts its license and source notice in the
package's `licenses/`.
- ffmpeg and ffprobe: `mwader/static-ffmpeg`, the build the server's CI
  tests against, static with musl, GPL-3.0-or-later.
- `pkill` and `nice`: static BusyBox from `busybox:<version>-musl`, GPL-2.0.
  The server runs both, and DSM has no `pkill`.

To raise a pin, read the new tag's per-arch manifests from the registry
(`registry-1.docker.io/v2/<image>/manifests/<tag>`), take each one's single
layer digest, and for ffmpeg the `wader/static-ffmpeg` commit that tagged
it.

------------------------------------------------------------------------
## Repository layout
- `spk/` the package's own files: `INFO.in`, `conf/`, `scripts/`, the
  install wizard, icons, and `package/` (the desktop icon and port file).
- `scripts/` build, check, release and Package Center source tooling.
- `test/dsm-sim.sh` the DSM lifecycle the container test drives.
- `licenses/` the GPL texts and the notices of the bundled tools.
- `container/compose.yaml` the Container Manager project.
- `changelog-synology.json` the release notes.


------------------------------------------------------------------------
*End of README*
