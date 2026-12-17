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
  fileSystems."/mnt/movies" = {
    device = "movies"; # virtiofs tag offered by the hypervisor
    fsType = "virtiofs";
    options = [
      "nofail" # boot normally while the hypervisor does not offer the share yet
      "noatime"
    ];
    noCheck = true; # nothing to fsck on a shared folder
  };
}
