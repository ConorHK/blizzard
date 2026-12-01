{
  # A jj workspace dialog beside Herdr's git worktree one, opened from the space menus in jj repos.
  homeModules.herdr =
    { config, ... }:
    {
      homeEnv.files = config.lib.herdr.modLinks "jj-workspace" ./jj-workspace;
    };
}
