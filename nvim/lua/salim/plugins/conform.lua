return {
	"stevearc/conform.nvim",
	event = { "BufWritePre" },
	cmd = { "ConformInfo" },
	keys = {
		{
			"<leader>cf",
			function()
				require("conform").format({ async = true }, function(err, did_edit)
					if not err and did_edit then
						vim.notify("Code formatted", vim.log.levels.INFO, { title = "Conform" })
					end
				end)
			end,
			mode = { "n", "v" },
			desc = "Format buffer",
		},
	},
	opts = {
		formatters_by_ft = {
			-- Go
			go = { "goimports", "gofmt" },

			-- Lua
			lua = { "stylua" },

			-- Web technologies
			javascript = { "prettier" },
			typescript = { "prettier" },
			javascriptreact = { "prettier" },
			typescriptreact = { "prettier" },
			json = { "prettier" },
			jsonc = { "prettier" },
			yaml = { "prettier" },
			markdown = { "prettier" },
			html = { "prettier" },
			css = { "prettier" },
			scss = { "prettier" },

			-- Python
			python = { "ruff_organize_imports", "ruff_format" },
			["htmldjango"] = { "djlint" },

			-- Shell
			sh = { "shfmt" },
			bash = { "shfmt" },

			-- Nix
			nix = { "nixfmt" },
		},
		-- Configure formatters
		formatters = {
			djlint = {
				prepend_args = { "--reformat", "--indent", "2" },
			},
		},
		default_format_opts = {
			lsp_format = "fallback",
		},
		format_on_save = {
			-- timeout_ms = 3000,
			-- lsp_format = "fallback",
		},
	},
	init = function()
		vim.o.formatexpr = "v:lua.require'conform'.formatexpr()"
	end,
}
