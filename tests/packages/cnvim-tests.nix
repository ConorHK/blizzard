{
  perSystem =
    { pkgs, self', ... }:
    {
      checks.cnvim-intellij = pkgs.runCommand "cnvim-intellij-test" { } ''
        export HOME=$TMPDIR
        mkdir -p project .config/cnvim
        touch project/pom.xml project/Foo.java
        cd project

        run() {
          WANT_INTELLIJ=$1 ${self'.packages.cnvim}/bin/nvim --headless \
            --cmd 'lua package.preload.jdtls = function() return { start_or_attach = function() vim.g.jdtls_started = true end } end' \
            Foo.java -c 'luafile ${./cnvim-intellij-test.lua}' -c 'qa!'
        }

        run 0
        echo 'require("config.intellij").setup({ server_path = "/no-server" })' > ~/.config/cnvim/local.lua
        run 1
        touch "$out"
      '';
    };
}
