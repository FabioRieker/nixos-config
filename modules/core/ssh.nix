# Key-only SSH for applying the config remotely. Keys live in ~/.ssh/authorized_keys, outside this repo.
{
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "prohibit-password";
    };
  };
}
