{ config, lib, ... }:
let
  # Instructions for every harness; each installs them in its own format.
  rules = {
    adhd-output = ./rules/adhd-output.md;
    engineering-standards = ./rules/engineering-standards.md;
    writing-style = ./rules/writing-style.md;
  };
in
{
  flake.modules.homeManager.ai =
    { pkgs, ... }:
    let
      # A skill is prompt text from a third party, so read the diff before moving the tag.
      simpleEnglish = pkgs.fetchFromGitHub {
        owner = "AminBlg";
        repo = "SimpleEnglish";
        tag = "v2.1.2";
        hash = "sha256-/2IZGQg5RaXsbB2a+anFlD6lLFIOuBzJxXCZVDNhW8I=";
      };
    in
    {
      imports = with config.flake.modules.homeManager; [
        pi
        claude
      ];
      programs = {
        ai = {
          inherit rules;
          skills.simple-english = "${simpleEnglish}/skills/simple-english";
          antigravity = {
            rules.adhd-output.enabled = lib.mkDefault false;
            skills.simple-english.enabled = lib.mkDefault false;
          };
        };
        pi = {
          settings = lib.mapAttrs (_: lib.mkDefault) {
            defaultProvider = "claude-bridge";
            defaultModel = "claude-opus-5-5";
            defaultThinkingLevel = "medium";
          };
          advisor.settings.model = lib.mkDefault "claude-bridge/claude-sonnet-5-5";
        };
      };
    };
}
