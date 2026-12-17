{
  services.automatic-timezoned.enable = true; # timezone from geolocation, nothing hard-coded
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_TIME = "es_ES.UTF-8";
    LC_MONETARY = "es_ES.UTF-8";
    LC_MEASUREMENT = "es_ES.UTF-8";
    LC_PAPER = "es_ES.UTF-8";
  };
  console.keyMap = "es";
}
