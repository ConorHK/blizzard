{
  homeModules.core =
    { lib, pkgs, ... }:
    {
      homeEnv.packages = lib.attrValues {
        inherit (pkgs)
          fd
          file
          httpie
          jq
          netcat
          net-snmp
          sshuttle
          unzip
          ;
      };
    };
}
