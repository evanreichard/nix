# Shared by llama-swap peers and Pi's direct provider catalogue so both expose the same IDs.
{ lib }:
provider: model:
let
  prefixes = provider.modelIdPrefixes or [ ];
  excluded = provider.excludeModelIds or [ ];
in
(prefixes == [ ] || lib.any (prefix: lib.hasPrefix prefix model.id) prefixes)
&& !(lib.elem model.id excluded)
