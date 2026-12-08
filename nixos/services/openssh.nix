{
  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = true;
    };
    extraConfig = ''
      Match Address 127.0.0.1,::1
          PasswordAuthentication no
          KbdInteractiveAuthentication no
    '';
  };
}
