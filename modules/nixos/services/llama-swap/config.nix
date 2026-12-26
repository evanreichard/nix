# llama-swap configuration.
#
# Models are one file per model under ./models, where the filename is the model ID; shared
# helpers are in ./lib. Per-backend knowledge - flag conventions, capacity arithmetic, request
# constraints - lives in AGENTS.md rather than in banner comments here.
{ pkgs }:
let
  inherit (pkgs) lib;

  llamaSwapLib = import ./lib.nix { inherit pkgs; };
  definitions = llamaSwapLib.importModels ./models;
  peerDefinitions = import ./peers.nix { inherit lib; };

  # Aethera Discovery Envelope - Derived from the same declarations existing clients read, so
  # tags, limits and reasoning profiles stay single-sourced instead of duplicated per model.
  aetheraEnvelope = model:
    let
      metadata = model.metadata or { };
      tags = metadata.tags or [ ];
      capabilities = lib.unique (
        lib.concatMap
          (tag:
            if tag == "vision" then [ "image-input" ]
            else if tag == "image-generation" then [ "image-generation" ]
            else if tag == "image-edit" then [ "image-edit" ]
            else [ ])
          tags
      );
      limits =
        lib.optionalAttrs (model.macros.ctx or null != null) {
          contextWindow = lib.toInt model.macros.ctx;
        }
        // lib.optionalAttrs (metadata.maxTokens or null != null) {
          maxOutputTokens = metadata.maxTokens;
        };
    in
    {
      version = 1;
    }
    // lib.optionalAttrs (capabilities != [ ]) { inherit capabilities; }
    // lib.optionalAttrs (metadata ? reasoning) { inherit (metadata) reasoning; }
    // lib.optionalAttrs (limits != { }) { inherit limits; };
in
{
  healthCheckTimeout = 500;

  models = lib.mapAttrs
    (
      _: model:
        # Internal References
        removeAttrs model [
          "backend"
          "placement"
        ]
        // {
          metadata = (model.metadata or { }) // {
            aethera = aetheraEnvelope model;
          };
        }
    )
    definitions;

  matrix = llamaSwapLib.mkMatrix definitions;

  peers = lib.mapAttrs
    (_: peer: removeAttrs peer [ "apiKeySecret" "apiKeySopsFile" ])
    peerDefinitions;
}
