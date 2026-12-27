# Reasoning profiles - the client-neutral source of truth for what each backend accepts.
#
# Record only verified native modes, levels, defaults and request controls. A profile says
# where a control lives, never how a particular client should send it: `location =
# "chat_template_kwargs"` denotes a nested template argument and `location = "request"` a
# top-level API field. pi-specific level mapping belongs in
# modules/home/programs/terminal/pi/lib.nix, which reads these.
let
  chatTemplateControl = parameter: {
    location = "chat_template_kwargs";
    inherit parameter;
  };
  requestControl = parameter: {
    location = "request";
    inherit parameter;
  };
  requestBudgetControl = parameter: {
    location = "request";
    inherit parameter;
    minimum = 0;
  };
in
{
  # Gemma 4's GGUF template defaults enable_thinking to false and exposes only a boolean toggle.
  gemma4 = {
    mode = "hybrid";
    defaults.enabled = false;
    controls.enabled = chatTemplateControl "enable_thinking";
  };

  # Unsloth's small Qwen3.5 GGUF templates default to non-thinking and expose only enable_thinking.
  qwen35 = {
    mode = "hybrid";
    defaults.enabled = false;
    controls.enabled = chatTemplateControl "enable_thinking";
  };

  # GPT-OSS has no Off state; the Harmony template accepts low, medium and high and defaults to medium.
  gptOss = {
    mode = "always";
    defaults.level = "medium";
    controls.level = requestControl "reasoning_effort" // {
      values = [
        "low"
        "medium"
        "high"
      ];
    };
  };

  inkling2Maya = {
    # Effort Zero - Even none can emit reasoning, particularly before a tool call, so there is
    # no Off switch and none is not advertised as a Pi-representable effort level.
    mode = "always";
    defaults.level = "high";
    controls.level = requestControl "reasoning_effort" // {
      values = [
        "minimal"
        "low"
        "medium"
        "high"
        "xhigh"
        "max"
      ];
    };
  };

  qwen4LlamaCpp = {
    mode = "hybrid";
    defaults = {
      enabled = true;
      level = "high";
      preserve = true;
    };
    # Request-Level Effort - llama-server accepts none as an off alias and reconciles enable_thinking itself.
    controls.level = requestControl "reasoning_effort" // {
      values = [
        "none"
        "low"
        "high"
        "xhigh"
      ];
    };
  };

  qwen4Strata = {
    mode = "hybrid";
    defaults.level = "high";
    controls.level = requestControl "reasoning_effort" // {
      values = [
        "none"
        "low"
        "high"
        "xhigh"
      ];
    };
  };

  qwen38LlamaCpp = {
    mode = "hybrid";
    defaults = {
      enabled = true;
      level = "xhigh";
      preserve = true;
    };
    controls = {
      enabled = chatTemplateControl "enable_thinking";
      level = chatTemplateControl "reasoning_effort" // {
        values = [
          "low"
          "medium"
          "xhigh"
        ];
      };
      preserve = chatTemplateControl "preserve_thinking";
      budgetTokens = requestBudgetControl "reasoning_budget_tokens" // {
        unlimited = -1;
      };
    };
  };

  # Same Qwen3.8 chat template as the llama.cpp profile - enable_thinking, reasoning_effort
  # ('xhigh' by default, and anything outside low/medium/xhigh raises inside the template)
  # and preserve_thinking. No budget control: reasoning_budget_tokens is a llama.cpp server
  # field, and this stack carries none of the Genesis patches that add thinking_token_budget.
  qwen38Vllm = {
    mode = "hybrid";
    defaults = {
      enabled = true;
      level = "xhigh";
      preserve = true;
    };
    controls = {
      enabled = chatTemplateControl "enable_thinking";
      level = chatTemplateControl "reasoning_effort" // {
        values = [
          "low"
          "medium"
          "xhigh"
        ];
      };
      preserve = chatTemplateControl "preserve_thinking";
    };
  };

  # Strata exposes Qwen's effort selector as a top-level OpenAI field. It accepts `none`
  # in addition to the three thinking levels and defaults to high when omitted.
  qwen38Strata = {
    mode = "hybrid";
    defaults.level = "high";
    controls.level = requestControl "reasoning_effort" // {
      values = [
        "none"
        "low"
        "medium"
        "high"
      ];
    };
  };

  # Mistral 5's chat template accepts low, high (default) and max, and the engine maps any other
  # requested effort onto the nearest accepted one, so none/off arrives as low. The model emits a
  # reasoning block even at low effort, which is why the mode is always rather than hybrid.
  mistral5Ninfer = {
    mode = "always";
    defaults.level = "high";
    controls.level = requestControl "reasoning_effort" // {
      values = [
        "low"
        "high"
        "max"
      ];
    };
  };

  museGlimmer15Ninfer = {
    mode = "hybrid";
    defaults.level = "xhigh";
    controls.level = requestControl "reasoning_effort" // {
      values = [
        "none"
        "low"
        "medium"
        "high"
        "xhigh"
      ];
    };
  };

  museGlimmerLlamaCpp = {
    mode = "always";
    defaults.level = "high";
    controls = {
      level = chatTemplateControl "reasoning_strength" // {
        values = [
          "low"
          "medium"
          "high"
          "xhigh"
        ];
      };
      budgetTokens = requestBudgetControl "reasoning_budget_tokens" // {
        unlimited = -1;
      };
    };
  };
}
