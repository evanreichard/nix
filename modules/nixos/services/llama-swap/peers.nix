{ lib }:
let
  registry = builtins.fromJSON (builtins.readFile ./providers/providers.json);
  selection = import ./providers/selection.nix { inherit lib; };

  catalogueFor = provider:
    builtins.fromJSON (
      builtins.readFile (
        (toString ./providers) + "/" + provider.modelsFile
      )
    );

  selectedModels = provider:
    builtins.filter (selection provider) (catalogueFor provider).data;

  toPeer = _: provider:
    let
      baseUrl = lib.removeSuffix "/" provider.baseUrl;
      models = selectedModels provider;
    in
    {
      proxy = "${lib.removeSuffix "/v1" baseUrl}/";
      models = map (model: model.id) models;
      contextWindows = builtins.listToAttrs (map (model: {
        name = model.id;
        value = model.context_length;
      }) models);
      apiKeySecret = provider.sopsSecret;
      apiKeySopsFile = provider.sopsFile;
    };
in
lib.mapAttrs toPeer registry
