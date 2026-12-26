# Glimmer NInfer Build

The Mistral-3090 fork pinned by `packages/ninfer` lacks the `muse_glimmer` backend;
its executable misidentifies the Glimmer artifact and fails on `bos_token_id`.
This upstream build intentionally remains separate so Glimmer changes do not regress Mistral.
The inherited media-source archive versions/hashes must match upstream `cmake/MediaSources.cmake`.
