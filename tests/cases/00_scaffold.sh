# 00_scaffold.sh — the scaffold entry and the skill frontmatter hold. No feature logic is tested here.
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"

cr_run bash "$ctl" version
cr_rc "version exits 0" 0
cr_out "version prints the skill name and a version number" '^crypto-research [0-9]+\.[0-9]+\.[0-9]+$'

cr_run bash "$ctl"
cr_rc "no subcommand is a usage error" 2

cr_run bash "$ctl" no-such-subcommand
cr_rc "an unknown subcommand is a usage error" 2

skill="$(cr_root)/SKILL.md"
cr_file "SKILL.md exists at the skill root" "$skill"
cr_has "frontmatter opens with a name" "$skill" '^name: crypto-research$'
cr_has "frontmatter carries a description" "$skill" '^description: .+'
