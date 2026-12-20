-- nixd: https://github.com/nix-community/nixd
-- cmd / filetypes / root_markers come from nvim-lspconfig's default; this only adds settings.
-- Option completion is evaluated from the shenfiles flake (same path on mac and pc).
local flake = vim.fn.expand("~/shenfiles/nix")
local get_flake = string.format('(builtins.getFlake "%s")', flake)

return {
	settings = {
		nixd = {
			nixpkgs = {
				-- Use the flake's locked nixpkgs so package completion matches what gets built.
				expr = string.format("import %s.inputs.nixpkgs { }", get_flake),
			},
			formatting = {
				command = { "nixfmt" },
			},
			options = {
				nixos = {
					expr = get_flake .. ".nixosConfigurations.pc.options",
				},
				["nix-darwin"] = {
					expr = get_flake .. '.darwinConfigurations."54L1M".options',
				},
				home_manager = {
					expr = get_flake .. ".nixosConfigurations.pc.options.home-manager.users.type.getSubOptions []",
				},
			},
		},
	},
}
