# Qwen4 Strata runtime image

This is the runtime recipe used for the Qwen4 trial: Strata v0.2.29, Q4-lite engine/control 0.1.77, CUDA 13, Linux amd64. The trial's Ubuntu 24.04 base is recorded by its resolved amd64 digest instead of the original floating tag. Engine/control archives and the upstream profile helper are SHA-256 checked by `build.sh`. Apt package versions are not frozen; rebuilt image digests can differ.

The image contains software only: no model weights, prepared artifacts, credentials, or trial outputs. Qwen4's prepared model directory and runtime configuration are supplied separately at launch. CUDA 13 requires NVIDIA driver 580.65 or newer. Use the GGUF `strata` executable, not the standalone `strata-q4-lite` program.

## Build

From the repository root on a Linux amd64 build host:

```sh
nix shell nixpkgs#docker nixpkgs#curl nixpkgs#util-linux -c bash \
  modules/nixos/services/llama-swap/strata-qwen4/build.sh \
  "$PWD/_scratch/strata-qwen4-build"
```

`DOCKER=/absolute/path/to/docker` overrides the CLI. On the inference host, use the real Docker client connected to the rootful Podman API at `/run/docker.sock`; the `podman-docker` shim targets a different container store. The helper builds a small temporary context containing only verified runtime inputs, retains the download cache, and does not push anything.

## Publish

After validation, using that same Docker CLI/store:

```sh
docker push gitea.va.reichard.io/evan/strata:qwen4-v0.2.29-engine0.1.77
docker image inspect gitea.va.reichard.io/evan/strata:qwen4-v0.2.29-engine0.1.77 \
  --format '{{json .RepoDigests}}'
```

Registry credentials belong to the client machine. If you logged in locally but the image lives on the inference host, forward its `/run/podman/podman.sock` over native SSH to a private local Unix socket, then use local `podman --remote --url unix:///path/to/socket push ...`. This uses the local saved login with the remote rootful image store; it does not require copying credential files to the host. Pulling the published digest through that same connection makes it available to llama-swap without requiring a service-account registry login.

Pin the returned registry digest in the Qwen4 launcher. Keep `:sm86` unchanged: the existing Qwen3.8 profile depends on that older image and its environment-based launcher. The Qwen4 image uses a JSON configuration instead.
