{ ... }:
# Movies folder shared by the hypervisor over virtiofs (tag "movies").
#
# Anything copied here lands straight in the media server's library. Everything
# else (browser downloads, game files...) stays local: ~/Downloads is untouched.
#
# Ownership: the guest kernel cannot remap uids on a virtiofs mount, so files are
# written with the guest user's uid/gid (1000:100) as seen by the hypervisor. The
# shared folder on the host side must therefore be writable by that uid (or by a
# group it belongs to) - that is configured on the hypervisor, not here.
{
  # A plain mount unit instead of fileSystems: it can be skipped, rather than
  # fail, when the hypervisor does not offer a share.
  systemd.mounts = [
    {
      what = "movies"; # virtiofs tag offered by the hypervisor
      where = "/mnt/movies";
      type = "virtiofs";
      options = "noatime";
      wantedBy = [ "multi-user.target" ];
      unitConfig.ConditionPathExistsGlob = "/sys/fs/virtiofs/*/tag";
    }
  ];
}
