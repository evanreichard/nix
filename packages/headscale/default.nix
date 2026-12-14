{ headscale
, fetchFromGitHub
}:

headscale.overrideAttrs (finalAttrs: _previousAttrs: {
  version = "0.29.8";

  src = fetchFromGitHub {
    owner = "juanfont";
    repo = "headscale";
    tag = "v${finalAttrs.version}";
    hash = "sha256-hb57o443dOI0PL0BiatIO0LjvjH5dOgjPXGNLCg8p0c=";
  };

  vendorHash = "sha256-ADl65VpgS3uKYX0dYkRPPKcOelD9sJdwlq+CA0eA7Nk=";
})
