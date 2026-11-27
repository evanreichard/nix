{ lib }:
let
  inherit (lib)
    mapAttrs
    filterAttrs
    any
    flatten
    listToAttrs
    nameValuePair
    optionalAttrs
    ;
in
{
  toPiOpenAIModels =
    { catalogue
    , filter ? (_: true)
    }:
    let
      pricePerMillion = value:
        (builtins.fromJSON (lib.removePrefix "$" value)) * 1000000;

      thinkingLevelMap = efforts:
        lib.genAttrs [ "off" "minimal" "low" "medium" "high" "xhigh" "max" ]
          (level:
            let
              native = if level == "off" then "none" else level;
            in
            if builtins.elem native efforts then native else null
          );

      toPiModel = model:
        let
          pricing = if model ? pricing then model.pricing else { };
          efforts =
            if model ? reasoning_parameters
            then model.reasoning_parameters.efforts or [ ]
            else [ ];
        in
        {
          id = model.id;
          name = model.name or model.id;
          input = model.input_modalities or [ "text" ];
          contextWindow = model.context_length or 128000;
          maxTokens = model.max_output_length or 16384;
          cost = {
            input = pricePerMillion (pricing.prompt or "0");
            output = pricePerMillion (pricing.completion or "0");
            cacheRead = pricePerMillion (pricing.input_cache_reads or "0");
            cacheWrite = pricePerMillion (pricing.input_cache_writes or "0");
          };
        }
        // optionalAttrs (builtins.elem "reasoning" (model.supported_features or [ ])) {
          reasoning = true;
          thinkingLevelMap = thinkingLevelMap efforts;
        };
    in
    map toPiModel (
      lib.sort (a: b: a.id < b.id) (builtins.filter filter catalogue.data)
    );

  toPiModels =
    llamaSwapConfig:
    let
      hasType = type: model: any (t: t == type) (model.metadata.tags or [ ]);

      piReasoningLevels = [
        "minimal"
        "low"
        "medium"
        "high"
        "xhigh"
        "max"
      ];

      controlAttrs =
        controls: controlName: value:
        let
          control = controls.${controlName} or null;
        in
        optionalAttrs (control != null && control.location == "chat_template_kwargs") {
          ${control.parameter} = value;
        };

      levelIndex = listToAttrs (lib.imap0 (index: level: nameValuePair level index) piReasoningLevels);

      # Nearest Native Level - pi forwards an unmapped level verbatim (`map[level] ?? level`),
      # so a null entry means a strict backend answers 400 instead of falling back. Resolving
      # every pi level to a real native one keeps the whole UI ladder usable; ties go to the
      # higher effort.
      nearestNativeLevel =
        nativeLevels: level:
        let
          distance = native: let d = levelIndex.${native} - levelIndex.${level}; in if d < 0 then -d else d;
          closer =
            best: native:
            if best == null || distance native < distance best || levelIndex.${native} > levelIndex.${best} && distance native == distance best then
              native
            else
              best;
        in
        builtins.foldl' closer null nativeLevels;

      mkThinkingLevelMap =
        reasoning:
        let
          controls = reasoning.controls or { };
          levelControl = controls.level or null;
          budgetControl = controls.budgetTokens or null;
          nativeLevels = if levelControl == null then [ ] else levelControl.values or [ ];
          nativeEffortLevels = builtins.filter (level: level != "none") nativeLevels;
          supportsPiTokenBudget =
            budgetControl != null
            && budgetControl.location == "request"
            && budgetControl.parameter == "thinking_token_budget";
          mappedLevels = listToAttrs (
            map (
              level:
              nameValuePair level (
                if builtins.elem level nativeLevels then level else nearestNativeLevel nativeEffortLevels level
              )
            ) piReasoningLevels
          );
        in
        optionalAttrs ((reasoning.mode or "hybrid") == "always") { off = null; }
        // optionalAttrs (levelControl != null && builtins.elem "none" nativeLevels) { off = "none"; }
        // (
          if levelControl != null then
            mappedLevels
          else if supportsPiTokenBudget then
            { }
          else
            {
              minimal = null;
              low = null;
              medium = null;
              high = "high";
              xhigh = null;
              max = null;
            }
        );

      mkReasoningCompat =
        reasoning:
        let
          controls = reasoning.controls or { };
          budgetControl = controls.budgetTokens or null;
          enabledControl = controls.enabled or null;
          chatTemplateKwargs =
            controlAttrs controls "enabled" { "$var" = "thinking.enabled"; }
            // controlAttrs controls "level" { "$var" = "thinking.effort"; }
            // controlAttrs controls "preserve" (reasoning.defaults.preserve or true);
          supportsPiTokenBudget =
            budgetControl != null
            && budgetControl.location == "request"
            && budgetControl.parameter == "thinking_token_budget";
          # Top-Level Thinking Toggle - pi's "openai" format can only disable thinking through a
          # `thinkingLevelMap.off` string, which hybrid profiles do not have, so turning thinking
          # off would silently do nothing. Its "qwen" format sends `enable_thinking` alongside
          # `reasoning_effort`, which is the pair a profile with request-located controls needs.
          sendsTopLevelThinkingToggle =
            enabledControl != null
            && enabledControl.location == "request"
            && enabledControl.parameter == "enable_thinking";
        in
        optionalAttrs (chatTemplateKwargs != { }) {
          thinkingFormat = "chat-template";
          inherit chatTemplateKwargs;
        }
        // optionalAttrs (chatTemplateKwargs == { } && sendsTopLevelThinkingToggle) {
          thinkingFormat = "qwen";
        }
        // optionalAttrs supportsPiTokenBudget {
          supportsThinkingTokenBudget = true;
        };

      codingModels = filterAttrs (_name: model: hasType "coding" model) (llamaSwapConfig.models or { });

      localModels = mapAttrs (
        name: model:
        let
          reasoning = model.metadata.reasoning or null;
          reasoningCompat = if reasoning == null then { } else mkReasoningCompat reasoning;
          streamTimeoutAttrs = optionalAttrs (model.metadata.streamIdleTimeoutMs or null != null) {
            streamIdleTimeoutMs = model.metadata.streamIdleTimeoutMs;
          };
          reasoningAttrs =
            if reasoning != null then
              {
                reasoning = true;
                thinkingLevelMap = mkThinkingLevelMap reasoning;
              }
              // optionalAttrs (reasoningCompat != { } || streamTimeoutAttrs != { }) {
                compat = reasoningCompat // streamTimeoutAttrs;
              }
            else
              optionalAttrs (hasType "reasoning" model) {
                reasoning = true;
              };
        in
        {
          id = name;
          inherit (model) name;
        }
        // optionalAttrs (model.macros.ctx or null != null) {
          contextWindow = lib.toInt model.macros.ctx;
        }
        // optionalAttrs (model.metadata.maxTokens or null != null) {
          maxTokens = model.metadata.maxTokens;
        }
        // optionalAttrs (hasType "vision" model) {
          input = [
            "text"
            "image"
          ];
        }
        // reasoningAttrs
      ) codingModels;

      peerModels = listToAttrs (
        flatten (
          map
            (
              peer:
              map
                (
                  modelName:
                  nameValuePair modelName (
                    {
                      id = modelName;
                      name = modelName;
                    }
                    // optionalAttrs (peer.contextWindows ? ${modelName}) {
                      contextWindow = peer.contextWindows.${modelName};
                    }
                  )
                )
                peer.models
            )
            (builtins.attrValues (llamaSwapConfig.peers or { }))
        )
      );
    in
    builtins.attrValues (localModels // peerModels);
}
