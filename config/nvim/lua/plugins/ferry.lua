-- ferry: edit a repo that stays on another machine from the Neovim on this one
-- (github.com/Nikhil-Paleti/ferry). :Ferry picks a repo, or a machine from your ssh config.
-- Loads on :Ferry; it needs Neovim 0.13 on both machines.
return {
  { "Nikhil-Paleti/ferry", cmd = "Ferry" },
}
