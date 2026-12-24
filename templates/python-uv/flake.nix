{
  description = "Python project managed by uv";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
    in
    {
      devShells.x86_64-linux.default = pkgs.mkShell {
        packages = with pkgs; [
          python3
          uv
          ruff
          pyright
        ];
        # uv keeps the venv in .venv; use the shell's Python, not a download
        env.UV_PYTHON_DOWNLOADS = "never";
        shellHook = ''
          # after `uv init`: keep .venv in step with pyproject.toml and use it
          if [ -f pyproject.toml ]; then uv sync --quiet && . .venv/bin/activate; fi
        '';
      };
    };
}
