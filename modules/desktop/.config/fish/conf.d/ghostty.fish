status is-interactive; or return
test "$TERM_PROGRAM" = ghostty; or return
set -q TMUX; and return
set -q ZELLIJ; and return

# `set -U DOTS_MUX zellij` trades tmux for zellij, which the zellij
# package installs. Every window attaches the session named main as a
# client of its own, which shows its own tab, and a closed window
# detaches. `set -eU DOTS_MUX` returns to tmux.
if test "$DOTS_MUX" = zellij; and command -q zellij
    exec zellij attach --create main
end

command -q tmux; or return

# Ghostty runs tmux as its multiplexer. The first window attaches the
# session named main, or creates it, so a closed window detaches instead of
# killing its shells, as WezTerm's mux domain does. Each further window,
# tab, or split joins a session grouped with main: it shares main's tmux
# windows but shows its own, and it ends when Ghostty closes it.
if test -n "$(tmux list-clients -t main 2>/dev/null)"
    exec tmux new-session -t main \; set-option destroy-unattached on
end
exec tmux new-session -A -s main
