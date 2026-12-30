# https://huggingface.co/Kryzern/Ember-Glimmer-1.5-30B
# EXL3 4.06 bpw checkpoint of Muse Glimmer 1.5 30B with the bundled 6-bpw EXL3 vision tower and
# the Honkware 2.8-bpw DFlash-2 assistant (auto-loaded from <model>/assistant).
{ pkgs, lib, backends, reasoning }:
{
  name = "Muse Glimmer 1.5 30B Ember VL (EXL3, DFlash2, 256K)";
  backend = "ember-glimmer";
  placement = "cuda0";
  macros.ctx = "262144";
  cmd = ''
    ${backends.ember-glimmer}/bin/ember-glimmer-serve \
      --model /mnt/ssd/Ember/Ember-Glimmer-1.5-30B \
      --max-context ''${ctx} \
      --port ''${PORT} \
      --bind 127.0.0.1 \
      --model-id muse-glimmer-1.5-30b-ember
  '';
  metadata = {
    tags = [
      "text-generation"
      "vision"
      "coding"
      "reasoning"
    ];
    reasoning = reasoning.museGlimmer15Ember;
    maxTokens = 16384;
    streamIdleTimeoutMs = 900000;
  };
}
